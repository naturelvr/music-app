import Foundation

/// Gets audio links the direct way (0.29.0): one small request per song instead of YouTubeKit's
/// watch page plus three clients. Needs a visitor ID, fetched once and kept for a day.
/// When it can't deliver, the caller uses YouTubeKit as before.
actor DirectLinkSource {
    enum Outcome: Sendable {
        case stream(ResolvedStream)
        /// Use YouTubeKit; the text says why, nil when the direct way is paused.
        case unavailable(String?)
    }

    private struct Visitor: Codable {
        let id: String
        let at: Date
    }

    private struct RequestFailed: LocalizedError {
        let errorDescription: String?
    }

    /// `ResolvedStream.source` of these links.
    static let sourceName = "direct"
    /// Off since 0.29.1: the phone's player was refused these links. Switch on the debug screen.
    static let isOnKey = "debug.directLinks"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: isOnKey) }
    private static let visitorKey = "youtubeVisitor"
    private static let visitorLife: TimeInterval = 24 * 60 * 60
    private static let requestTimeout: TimeInterval = 4
    /// Coming back to the app within this time doesn't open the connection again.
    private static let warmUpSpacing: TimeInterval = 60
    private static let host = "https://www.youtube.com"

    /// No cookies: YouTubeKit's requests leave cookies of another visitor in the shared session.
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = DirectLinkSource.requestTimeout
        configuration.timeoutIntervalForResource = DirectLinkSource.requestTimeout
        return URLSession(configuration: configuration)
    }()

    private var gate = DirectLinkGate()
    private var visitor: Visitor?
    private var visitorTask: Task<Visitor, any Error>?
    private var warmedAt: Date?

    init() {
        visitor = UserDefaults.standard.data(forKey: Self.visitorKey)
            .flatMap { try? JSONDecoder().decode(Visitor.self, from: $0) }
    }

    /// Opens the connection to YouTube and gets the visitor ID, so the first tap doesn't wait for them.
    func warmUp() async {
        if let warmedAt, Date().timeIntervalSince(warmedAt) < Self.warmUpSpacing { return }
        warmedAt = Date()
        do {
            if freshVisitor == nil {
                _ = try await currentVisitor()
            } else if let url = URL(string: Self.host + "/generate_204") {
                _ = try await session.data(from: url)
            }
        } catch {
            // Offline or slow: the first song does this itself.
            warmedAt = nil
        }
    }

    /// Throws only when cancelled or offline, where YouTubeKit couldn't help either.
    func stream(for videoID: String) async throws -> Outcome {
        guard gate.isOpen(at: Date()) else { return .unavailable(nil) }
        let clock = ContinuousClock()
        let start = clock.now
        let before = MemoryProbe.read()
        do {
            var visitor = try await currentVisitor()
            var answer = try await ask(videoID, as: visitor)
            if case .botCheck = answer {
                // The visitor ID may be too old or from another network: once more with a new one.
                forget(visitor)
                visitor = try await currentVisitor()
                answer = try await ask(videoID, as: visitor)
            }
            switch answer {
            case let .audio(audio):
                return .stream(Self.resolved(audio, ms: (clock.now - start).milliseconds, before: before))
            case let .notPlayable(reason):
                // The song's fault, not the direct way's. YouTubeKit asks more clients and names the reason.
                return .unavailable(reason)
            case let .botCheck(reason):
                forget(visitor)
                gate.failed(at: Date())
                return .unavailable(reason)
            case let .noLink(reason):
                gate.failed(at: Date())
                return .unavailable(reason)
            }
        } catch {
            try Task.checkCancellation()
            if let error = error as? URLError, error.code == .notConnectedToInternet { throw error }
            gate.failed(at: Date())
            return .unavailable(error.localizedDescription)
        }
    }

    /// A direct link made sound.
    func linkPlayed() { gate.played() }

    /// YouTube refused a direct link, or it never got going.
    func linkFailed() { gate.failed(at: Date()) }

    // MARK: Requests

    private func ask(_ videoID: String, as visitor: Visitor) async throws -> DirectLink.Answer {
        let data = try await post("player", body: DirectLink.playerBody(videoID: videoID), visitorID: visitor.id)
        return DirectLink.answer(from: data, videoID: videoID)
    }

    private var freshVisitor: Visitor? {
        visitor.flatMap { Date().timeIntervalSince($0.at) < Self.visitorLife ? $0 : nil }
    }

    /// The kept visitor ID, or a new one. Callers at the same time share one request.
    private func currentVisitor() async throws -> Visitor {
        if let freshVisitor { return freshVisitor }
        if let visitorTask { return try await visitorTask.value }
        let task = Task {
            let data = try await self.post("visitor_id", body: DirectLink.visitorBody(), visitorID: nil)
            guard let id = DirectLink.visitorID(from: data) else {
                throw RequestFailed(errorDescription: "no visitor ID in the answer")
            }
            return Visitor(id: id, at: Date())
        }
        visitorTask = task
        defer { visitorTask = nil }
        let new = try await task.value
        visitor = new
        UserDefaults.standard.set(try? JSONEncoder().encode(new), forKey: Self.visitorKey)
        return new
    }

    /// Only if it is still the kept one: another song may have replaced it already.
    private func forget(_ old: Visitor) {
        guard visitor?.id == old.id else { return }
        visitor = nil
        UserDefaults.standard.removeObject(forKey: Self.visitorKey)
    }

    private func post(_ endpoint: String, body: Data, visitorID: String?) async throws -> Data {
        guard let url = URL(string: "\(Self.host)/youtubei/v1/\(endpoint)?prettyPrint=false") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        for (name, value) in DirectLink.headers { request.setValue(value, forHTTPHeaderField: name) }
        if let visitorID { request.setValue(visitorID, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw RequestFailed(errorDescription: "\(endpoint): HTTP \(status)") }
        return data
    }

    private static func resolved(_ audio: DirectLink.Audio, ms: Double, before: MemoryProbe.Reading?) -> ResolvedStream {
        let after = MemoryProbe.read()
        let timing = ExtractTiming(
            fetchMs: ms, waitMs: 0, beforeFetch: before, afterFetch: after, afterWait: after,
            chosenItag: audio.itag, chosenSource: sourceName, chosenAdWait: nil,
            clients: ["direct request as visionOS: OK"]
        )
        return ResolvedStream(
            url: audio.url,
            codec: audio.codec,
            bitrate: audio.bitrate,
            expiresAt: YouTubeKitResolver.expiry(of: audio.url),
            duration: YouTubeKitResolver.queryValue("dur", in: audio.url).flatMap(Double.init),
            timing: timing,
            source: sourceName,
            availableAt: Date(),
            fallbacks: []
        )
    }
}
