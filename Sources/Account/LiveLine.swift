import Foundation

/// Hears within a moment that another device saved (0.58.0): Supabase Realtime, a channel only the person's own devices can
/// join. It only says that something is new; what it is, is fetched as always. Open while Vela is on the screen.
@MainActor
final class LiveLine {
    private let onNews: @MainActor () -> Void
    private let note: @MainActor (String) -> Void
    private var task: Task<Void, Never>?
    private var socket: URLSessionWebSocketTask?

    init(onNews: @escaping @MainActor () -> Void, note: @escaping @MainActor (String) -> Void) {
        self.onNews = onNews
        self.note = note
    }

    func start(person: String, device: UUID) {
        guard task == nil else { return }
        task = Task { [weak self] in
            var tries = 0
            while !Task.isCancelled {
                await Connectivity.waitUntilOnline()
                let start = ContinuousClock.now
                await self?.connect(person, device.uuidString.lowercased())
                // It held for a while: from the start again.
                tries = ContinuousClock.now - start > .seconds(60) ? 0 : tries + 1
                try? await Task.sleep(for: .seconds([1, 2, 5, 10, 30, 120][min(tries, 5)]))
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        // Waiting for the next message doesn't end by itself.
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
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

    private struct Join: Encodable, Sendable {
        struct Config: Encodable, Sendable {
            struct Broadcast: Encodable, Sendable {
                var ack = false
                var own = false
                private enum CodingKeys: String, CodingKey { case ack, own = "self" }
            }
            struct Presence: Encodable, Sendable { var enabled = false }
            var broadcast = Broadcast()
            var presence = Presence()
            var isPrivate = true
            private enum CodingKeys: String, CodingKey { case broadcast, presence, isPrivate = "private" }
        }
        var config = Config()
        let access_token: String
    }

    private struct Key: Encodable, Sendable { let access_token: String }

    private struct Message: Decodable {
        struct Payload: Decodable {
            struct News: Decodable { var device: String? }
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

    /// The other side may be silent: an answer to the last heartbeat came.
    private final class Pulse {
        var isAnswered = true
    }

    /// Returns when the line is broken.
    private func connect(_ person: String, _ me: String) async {
        guard let first = await AccountServer.shared.lineKey(), let url = AccountServer.shared.lineAddress, !Task.isCancelled else { return }
        let socket = URLSession.shared.webSocketTask(with: url)
        self.socket = socket
        socket.resume()
        let topic = "realtime:library:" + person
        func send(_ topic: String, _ event: String, _ payload: some Encodable & Sendable, _ ref: Int) async -> Bool {
            guard let data = try? JSONEncoder().encode(Out(topic: topic, event: event, payload: payload, ref: String(ref))) else { return false }
            return (try? await socket.send(.string(String(decoding: data, as: UTF8.self)))) != nil
        }
        defer {
            socket.cancel(with: .goingAway, reason: nil)
            if self.socket === socket { self.socket = nil }
        }
        guard await send(topic, "phx_join", Join(access_token: first.access), 1) else { return }

        let pulse = Pulse()
        let beats = Task {
            var count = 1, expires = first.expires
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.beat)
                guard !Task.isCancelled else { return }
                // The one before wasn't answered: the iPhone slept, or the network is another one.
                guard pulse.isAnswered else { return socket.cancel(with: .goingAway, reason: nil) }
                pulse.isAnswered = false
                count += 1
                guard await send("phoenix", "heartbeat", Nothing(), count) else { return }
                if expires < Date().addingTimeInterval(55), let new = await AccountServer.shared.lineKey() {
                    expires = new.expires
                    _ = await send(topic, "access_token", Key(access_token: new.access), count)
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
            pulse.isAnswered = true
            guard let message = try? JSONDecoder().decode(Message.self, from: data) else { continue }
            switch message.event {
            case "phx_reply" where message.topic == topic && message.ref == "1":
                guard message.payload?.status == "ok" else { return note("line: not let in") }
                note("line: connected")
                // What came while nobody listened.
                onNews()
            case "broadcast" where message.payload?.event == "saved":
                if message.payload?.payload?.device?.lowercased() != me { onNews() }
            case "phx_close" where message.topic == topic, "phx_error" where message.topic == topic:
                return note("line: closed")
            default: break
            }
        }
        if !Task.isCancelled { note("line: broken") }
    }
}
