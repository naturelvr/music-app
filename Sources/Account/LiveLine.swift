import Foundation

/// Another device of the person, with Vela open.
struct OtherDevice: Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable { case phone, laptop }
    let id: String
    let kind: Kind
    let name: String
}

/// Between the person's own devices (0.58.0): Supabase Realtime, a channel only they can join. Says within a moment that another
/// device saved; what it is, is fetched as always. The devices also see each other here, and talk (0.59.0, `DeviceTalk`).
@MainActor
final class LiveLine {
    enum Event {
        case joined, broken
        /// Another device saved.
        case news
        case devices([String: OtherDevice])
        case talk(String, Data)
    }

    /// What is said, with its event's name.
    struct Words: Sendable {
        let event: String
        let data: Data
        init?(_ event: String, _ words: some Encodable) {
            guard let data = try? JSONEncoder().encode(words) else { return nil }
            (self.event, self.data) = (event, data)
        }
    }

    private let tell: @MainActor (Event) -> Void
    private let note: @MainActor (String) -> Void
    private var task: Task<Void, Never>?
    private var socket: URLSessionWebSocketTask?
    private var topic = ""
    /// Joined: what is said here gets there.
    private(set) var isOpen = false
    var isRunning: Bool { task != nil }
    private var count = 100
    private var tries = 0
    private var nap: Task<Void, Never>?
    /// The other side may be silent: an answer to the last heartbeat came.
    private var isAnswered = true
    /// By the server's names for their connections: one device can have two for a moment.
    private var seen: [String: OtherDevice] = [:]
    private var saying: Task<Void, Never>?

    init(tell: @escaping @MainActor (Event) -> Void, note: @escaping @MainActor (String) -> Void) {
        self.tell = tell
        self.note = note
    }

    func start(person: String, device: UUID) {
        guard task == nil else { return }
        tries = 0
        task = Task { [weak self] in
            while !Task.isCancelled {
                await Connectivity.waitUntilOnline()
                let start = ContinuousClock.now
                await self?.connect(person, device.uuidString.lowercased())
                guard !Task.isCancelled else { return }
                await self?.rest(after: ContinuousClock.now - start)
            }
        }
    }

    private func rest(after time: Duration) async {
        // It held for a while: from the start again.
        tries = time > .seconds(60) ? 0 : tries + 1
        let seconds = [1, 2, 5, 10, 30, 120][min(tries, 5)]
        let nap = Task { _ = try? await Task.sleep(for: .seconds(seconds)) }
        self.nap = nap
        await nap.value
        self.nap = nil
    }

    func stop() {
        task?.cancel()
        task = nil
        nap?.cancel()
        // Waiting for the next message doesn't end by itself.
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        isOpen = false
        seen = [:]
    }

    /// The iPhone may have slept: a line that is dead is found out now, not with the next heartbeat.
    func wake() {
        tries = 0
        nap?.cancel()
        guard isOpen, let socket else { return }
        isAnswered = false
        Task {
            _ = await send(to: socket, "phoenix", "heartbeat", Nothing())
            try? await Task.sleep(for: .seconds(2))
            if !isAnswered, self.socket === socket { socket.cancel(with: .goingAway, reason: nil) }
        }
    }

    // MARK: Saying

    /// Connecting takes a moment. Later than this it is lost.
    private static let waits = Duration.seconds(3)

    /// In the order asked for. `make` runs away from the main thread: a queue can be long.
    func say(_ make: @escaping @Sendable () -> [Words]) {
        guard task != nil else { return }
        let before = saying, asked = ContinuousClock.now
        saying = Task { [weak self] in
            await before?.value
            let words = await Task.detached(priority: .userInitiated) {
                make().map { (event: $0.event, said: DeviceTalk.Said(data: LibraryParcel.pack("", $0.data))) }
            }.value
            while let self, !self.isOpen, self.task != nil, ContinuousClock.now - asked < Self.waits { try? await Task.sleep(for: .milliseconds(50)) }
            for word in words {
                guard let self, self.isOpen, let socket = self.socket else { return }
                _ = await self.send(to: socket, self.topic, "broadcast", Talk(event: word.event, payload: word.said))
            }
        }
    }

    // MARK: Messages

    private struct Out<Payload: Encodable & Sendable>: Encodable, Sendable {
        let topic: String
        let event: String
        let payload: Payload
        let ref: String
        var join_ref = "1"
    }

    private struct Nothing: Encodable, Sendable {}

    private struct Talk: Encodable, Sendable {
        let event: String
        var type = "broadcast"
        let payload: DeviceTalk.Said
    }

    private struct Track: Encodable, Sendable {
        struct Me: Encodable, Sendable {
            var kind = OtherDevice.Kind.phone
            var name = "iPhone"
        }
        var type = "presence"
        var event = "track"
        var payload = Me()
    }

    private struct Join: Encodable, Sendable {
        struct Config: Encodable, Sendable {
            struct Broadcast: Encodable, Sendable {
                var ack = false
                var own = false
                private enum CodingKeys: String, CodingKey { case ack, own = "self" }
            }
            struct Presence: Encodable, Sendable {
                var enabled = true
                let key: String
            }
            var broadcast = Broadcast()
            let presence: Presence
            var isPrivate = true
            private enum CodingKeys: String, CodingKey { case broadcast, presence, isPrivate = "private" }
        }
        let config: Config
        let access_token: String
    }

    private struct Key: Encodable, Sendable { let access_token: String }

    private struct Message: Decodable {
        struct Payload: Decodable {
            struct News: Decodable { var device, data: String? }
            var status: String?
            var event: String?
            var payload: News?
        }
        var topic: String
        var event: String
        var ref: String?
        var payload: Payload?
    }

    private enum Seen {
        struct Device: Decodable {
            struct Meta: Decodable { var phx_ref: String, kind: OtherDevice.Kind?, name: String? }
            var metas: [Meta]
        }
        struct Change: Decodable { var joins, leaves: [String: Device] }
        struct All: Decodable { var payload: [String: Device] }
        struct Diff: Decodable { var payload: Change }
    }

    private func see(_ came: [String: Seen.Device], _ gone: [String: Seen.Device], but me: String) {
        for (id, device) in came where id != me {
            for meta in device.metas { seen[meta.phx_ref] = OtherDevice(id: id, kind: meta.kind ?? .laptop, name: meta.name ?? "Laptop") }
        }
        for meta in gone.values.flatMap(\.metas) { seen[meta.phx_ref] = nil }
        tell(.devices(Dictionary(seen.values.map { ($0.id, $0) }) { first, _ in first }))
    }

    private func send(to socket: URLSessionWebSocketTask, _ topic: String, _ event: String, _ payload: some Encodable & Sendable, ref: String? = nil) async -> Bool {
        count += 1
        guard let data = try? JSONEncoder().encode(Out(topic: topic, event: event, payload: payload, ref: ref ?? String(count))) else { return false }
        return (try? await socket.send(.string(String(decoding: data, as: UTF8.self)))) != nil
    }

    private static let beat = Duration.seconds(25)

    /// Returns when the line is broken.
    private func connect(_ person: String, _ me: String) async {
        guard let first = await AccountServer.shared.lineKey(), let url = AccountServer.shared.lineAddress, !Task.isCancelled else { return }
        let socket = URLSession.shared.webSocketTask(with: url)
        self.socket = socket
        socket.resume()
        let topic = "realtime:library:" + person
        self.topic = topic
        defer {
            socket.cancel(with: .goingAway, reason: nil)
            // Not after `stop`: another one may be there.
            if self.socket === socket {
                self.socket = nil
                let wasOpen = isOpen
                isOpen = false
                seen = [:]
                if wasOpen { tell(.broken) }
            }
        }
        guard await send(to: socket, topic, "phx_join", Join(config: .init(presence: .init(key: me)), access_token: first.access), ref: "1") else { return }

        isAnswered = true
        let beats = Task {
            var expires = first.expires
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.beat)
                guard !Task.isCancelled else { return }
                // The one before wasn't answered: the iPhone slept, or the network is another one.
                guard isAnswered else { return socket.cancel(with: .goingAway, reason: nil) }
                isAnswered = false
                guard await send(to: socket, "phoenix", "heartbeat", Nothing()) else { return }
                if expires < Date().addingTimeInterval(55), let new = await AccountServer.shared.lineKey() {
                    expires = new.expires
                    _ = await send(to: socket, topic, "access_token", Key(access_token: new.access))
                }
            }
        }
        defer { beats.cancel() }

        while !Task.isCancelled, let got = try? await socket.receive() {
            guard self.socket === socket else { return }
            let data = switch got {
            case let .string(text): Data(text.utf8)
            case let .data(data): data
            @unknown default: Data()
            }
            isAnswered = true
            guard let message = try? JSONDecoder().decode(Message.self, from: data) else { continue }
            switch message.event {
            case "phx_reply" where message.topic == topic && message.ref == "1":
                guard message.payload?.status == "ok" else { return note("line: not let in") }
                note("line: connected")
                _ = await send(to: socket, topic, "presence", Track())
                guard self.socket === socket else { return }
                isOpen = true
                tell(.joined)
                // What came while nobody listened.
                tell(.news)
            case "presence_state":
                seen = [:]
                if let all = try? JSONDecoder().decode(Seen.All.self, from: data) { see(all.payload, [:], but: me) }
            case "presence_diff":
                if let change = try? JSONDecoder().decode(Seen.Diff.self, from: data).payload { see(change.joins, change.leaves, but: me) }
            case "broadcast" where message.payload?.event == "saved":
                if message.payload?.payload?.device?.lowercased() != me { tell(.news) }
            case "broadcast":
                if let event = message.payload?.event, let words = message.payload?.payload?.data.flatMap({ LibraryParcel.unpack("", $0) }) { tell(.talk(event, words)) }
            case "phx_close" where message.topic == topic, "phx_error" where message.topic == topic:
                return note("line: closed")
            default: break
            }
        }
        if !Task.isCancelled { note("line: broken") }
    }
}
