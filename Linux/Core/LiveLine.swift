import Foundation

/// Hears from the server within a moment that another device saved (LINUX.md, syncing 11): Supabase Realtime, a channel only the
/// person's own devices can join. It only says that something is new; what it is, is fetched as always.
@MainActor
final class LiveLine {
    private let onNews: () -> Void
    private var task: Task<Void, Never>?

    init(onNews: @escaping () -> Void) { self.onNews = onNews }

    func stop() {
        task?.cancel()
        task = nil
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
            struct News: Decodable, Sendable { var device: String? }
            var status: String?
            var event: String?
            var payload: News?
        }
        var topic: String
        var event: String
        var ref: String?
        var payload: Payload?
    }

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
        defer { socket.cancel(with: .goingAway, reason: nil) }
        let topic = "realtime:library:" + person
        func send(_ topic: String, _ event: String, _ payload: [String: Any], _ ref: String) async -> Bool {
            let message: [String: Any] = ["topic": topic, "event": event, "payload": payload, "ref": ref, "join_ref": "1"]
            guard let data = try? JSONSerialization.data(withJSONObject: message) else { return false }
            return (try? await socket.send(.string(String(decoding: data, as: UTF8.self)))) != nil
        }
        let config: [String: Any] = ["broadcast": ["ack": false, "self": false], "presence": ["enabled": false], "postgres_changes": [Any](), "private": true]
        guard await send(topic, "phx_join", ["config": config, "access_token": keys.access], "1") else { return }

        var expires = keys.expires, answered = true, count = 1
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
        while !Task.isCancelled, let got = try? await socket.receive() {
            let data = switch got {
            case let .string(text): Data(text.utf8)
            case let .data(data): data
            @unknown default: Data()
            }
            guard let message = try? JSONDecoder().decode(Message.self, from: data) else { continue }
            answered = true
            switch message.event {
            case "phx_reply" where message.topic == topic && message.ref == "1":
                guard message.payload?.status == "ok" else { return Log.write("line: not let in") }
                Log.write("line: connected")
                // What came while nobody listened.
                onNews()
            case "broadcast" where message.payload?.event == "saved":
                if message.payload?.payload?.device?.lowercased() != device.uuidString.lowercased() {
                    Log.write("line: something is new")
                    onNews()
                }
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
