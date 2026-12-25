import Foundation

/// Another device of the person, with Vela open.
struct OtherDevice: Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case phone, laptop }
    let id: String
    let kind: Kind
    let name: String
}

/// Says things on the live line, from any thread.
final class Voice: @unchecked Sendable {
    static let shared = Voice()
    private let lock = NSLock()
    private var line: (socket: URLSessionWebSocketTask, topic: String)?
    private var count = 100

    fileprivate func open(_ socket: URLSessionWebSocketTask, _ topic: String) { lock.withLock { line = (socket, topic) } }
    fileprivate func close(_ socket: URLSessionWebSocketTask) { lock.withLock { if line?.socket === socket { line = nil } } }

    private struct Message: Encodable {
        struct Payload: Encodable {
            let event: String
            var type = "broadcast"
            let payload: DeviceTalk.Said
        }
        let topic: String
        var event = "broadcast"
        let ref: String
        var join_ref = "1"
        let payload: Payload
    }

    /// Without a line it is lost (24).
    func say(_ event: String, _ words: some Encodable & Sendable) async {
        let (line, ref) = lock.withLock {
            count += 1
            return (self.line, count)
        }
        guard let line, let packed = try? Packing.pack("", JSONEncoder().encode(words)),
              let data = try? JSONEncoder().encode(Message(topic: line.topic, ref: String(ref), payload: .init(event: event, payload: .init(data: packed)))) else { return }
        try? await line.socket.send(.string(String(decoding: data, as: UTF8.self)))
    }
}

/// Hears from the server within a moment that another device saved (LINUX.md, syncing 11): Supabase Realtime, a channel only the
/// person's own devices can join. It only says that something is new; what it is, is fetched as always.
/// The devices also see each other here, and talk (24, `DeviceTalk`).
@MainActor
final class LiveLine {
    private let onNews: () -> Void
    private let tell: (Engine.Input) -> Void
    private var task: Task<Void, Never>?
    /// By the server's names for their connections: one device can have two for a moment.
    private var seen: [String: OtherDevice] = [:]
    private var open: (socket: URLSessionWebSocketTask, device: String)?

    init(onNews: @escaping () -> Void, tell: @escaping (Engine.Input) -> Void) {
        self.onNews = onNews
        self.tell = tell
    }

    func stop() {
        task?.cancel()
        task = nil
        // Waiting for the next message doesn't end by itself.
        guard let open else { return }
        Task {
            await Voice.shared.say(DeviceTalk.Bye.event, DeviceTalk.Bye(device: open.device))
            open.socket.cancel(with: .goingAway, reason: nil)
        }
    }

    /// Stays connected from now on. Only for an account that syncs: nothing is announced for others.
    func follow(_ shelf: Shelf) async {
        guard task == nil, await shelf.syncs, let person = Account.shared.person else { return }
        let device = await shelf.device
        guard task == nil else { return }
        task = Task { [weak self] in
            var tries = 0
            while !Task.isCancelled {
                await Connectivity.waitUntilOnline()
                let start = ContinuousClock.now
                await self?.connect(person.id, device)
                // It held for a while: from the start again.
                tries = ContinuousClock.now - start > .seconds(60) ? 0 : tries + 1
                try? await Task.sleep(for: .seconds([1, 2, 5, 10, 30, 120][min(tries, 5)]))
            }
        }
    }

    private struct Message: Decodable, Sendable {
        struct Payload: Decodable, Sendable {
            struct News: Decodable, Sendable { var device, data: String? }
            var status: String?
            var event: String?
            var payload: News?
        }
        var topic: String
        var event: String
        var ref: String?
        var payload: Payload?
    }

    private struct Seen: Decodable, Sendable {
        struct Device: Decodable, Sendable {
            struct Meta: Decodable, Sendable { var phx_ref: String, kind: OtherDevice.Kind?, name: String? }
            var metas: [Meta]
        }
        struct Change: Decodable, Sendable { var joins, leaves: [String: Device] }
        struct All: Decodable, Sendable { var payload: [String: Device] }
        struct Diff: Decodable, Sendable { var payload: Change }
    }

    private func see(_ came: [String: Seen.Device], _ gone: [String: Seen.Device], but me: String) {
        for (id, device) in came where id != me {
            for meta in device.metas { seen[meta.phx_ref] = OtherDevice(id: id, kind: meta.kind ?? .phone, name: meta.name ?? "iPhone") }
        }
        for meta in gone.values.flatMap(\.metas) { seen[meta.phx_ref] = nil }
        tell(.devices(Dictionary(seen.values.map { ($0.id, $0) }) { first, _ in first }))
    }

    /// "Laptop", or the name of a copy beside the normal Vela.
    private static let name = {
        let words = (ProcessInfo.processInfo.environment["VELA_COPY"] ?? "").split(separator: "-")
        return words.count > 1 ? words.map(\.capitalized).joined(separator: " ") : "Laptop"
    }()

    private static let longest = 1_000_000
    private static let beat = Duration.seconds(25)

    /// Returns when the line is broken.
    private func connect(_ person: String, _ device: UUID) async {
        guard let keys = await freshKeys(), let address = ServerDetails.values["VELA_SERVER_URL"], let key = ServerDetails.values["VELA_SERVER_KEY"],
              var parts = URLComponents(string: address) else { return }
        parts.scheme = parts.scheme == "http" ? "ws" : "wss"
        parts.path = "/realtime/v1/websocket"
        parts.queryItems = [URLQueryItem(name: "apikey", value: key), URLQueryItem(name: "vsn", value: "1.0.0")]
        guard let url = parts.url else { return }
        let socket = URLSession.shared.webSocketTask(with: url)
        socket.resume()
        let topic = "realtime:library:" + person, me = device.uuidString.lowercased()
        open = (socket, me)
        defer {
            if open?.socket === socket { open = nil }
            socket.cancel(with: .goingAway, reason: nil)
            Voice.shared.close(socket)
            seen = [:]
            tell(.lineBroken)
        }
        func send(_ topic: String, _ event: String, _ payload: [String: Any], _ ref: String) async -> Bool {
            let message: [String: Any] = ["topic": topic, "event": event, "payload": payload, "ref": ref, "join_ref": "1"]
            guard let data = try? JSONSerialization.data(withJSONObject: message) else { return false }
            return (try? await socket.send(.string(String(decoding: data, as: UTF8.self)))) != nil
        }
        let config: [String: Any] = ["broadcast": ["ack": false, "self": false], "presence": ["enabled": true, "key": me], "postgres_changes": [Any](), "private": true]
        guard await send(topic, "phx_join", ["config": config, "access_token": keys.access], "1") else { return }

        var expires = keys.expires, answered = true, count = 2
        let beats = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.beat)
                guard !Task.isCancelled else { return }
                // The one before wasn't answered: the laptop slept, or the network is another one.
                guard answered else { return socket.cancel(with: .goingAway, reason: nil) }
                answered = false
                count += 1
                guard await send("phoenix", "heartbeat", [:], String(count)) else { return }
                if expires < Date.now.addingTimeInterval(55), let new = await freshKeys() {
                    expires = new.expires
                    _ = await send(topic, "access_token", ["access_token": new.access], String(count))
                }
            }
        }
        defer { beats.cancel() }
        // Foundation on Linux gives a long message in slices of 16 KB at most, each as if it were a whole one.
        var begun = Data()
        while !Task.isCancelled, let got = try? await socket.receive() {
            let data = switch got {
            case let .string(text): Data(text.utf8)
            case let .data(data): data
            @unknown default: Data()
            }
            answered = true
            begun += data
            guard data.last == UInt8(ascii: "}") else { continue }
            var whole = begun
            var message = try? JSONDecoder().decode(Message.self, from: whole)
            if message == nil {
                // The end of the one before never came.
                message = try? JSONDecoder().decode(Message.self, from: data)
                whole = data
            }
            guard let message else {
                if begun.count > Self.longest { begun = Data() }
                continue
            }
            begun = Data()
            switch message.event {
            case "phx_reply" where message.topic == topic && message.ref == "1":
                guard message.payload?.status == "ok" else { return Log.write("line: not let in") }
                Log.write("line: connected")
                Voice.shared.open(socket, topic)
                let own = ["kind": OtherDevice.Kind.laptop.rawValue, "name": Self.name]
                _ = await send(topic, "presence", ["type": "presence", "event": "track", "payload": own], "2")
                tell(.joined(me))
                // What came while nobody listened.
                onNews()
            case "presence_state":
                seen = [:]
                if let all = try? JSONDecoder().decode(Seen.All.self, from: whole) { see(all.payload, [:], but: me) }
            case "presence_diff":
                if let change = try? JSONDecoder().decode(Seen.Diff.self, from: whole) { see(change.payload.joins, change.payload.leaves, but: me) }
            case "broadcast" where message.payload?.event == "saved":
                if message.payload?.payload?.device?.lowercased() != me {
                    Log.write("line: something is new")
                    onNews()
                }
            case "broadcast":
                if let event = message.payload?.event, let words = message.payload?.payload?.data.flatMap({ Packing.unpack("", $0) }) { tell(.talk(event, words)) }
            case "phx_close" where message.topic == topic, "phx_error" where message.topic == topic:
                return Log.write("line: closed")
            default: break
            }
        }
        Log.write("line: broken")
    }

    /// `AccountServer` gets new keys by itself when it asks for something and the old ones are nearly over; they are in the keyring then.
    private func freshKeys() async -> AccountKeys? {
        func saved() async -> AccountKeys? { await Task.detached { if case let .keys(keys) = AccountKeys.read() { keys } else { nil } }.value }
        let keys = await saved()
        if let keys, keys.expires > Date.now.addingTimeInterval(60) { return keys }
        guard (try? await AccountServer.shared.send(.savedLibrary)) != nil else { return nil }
        return await saved()
    }
}
