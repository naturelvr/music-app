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
        /// Whether its links serve whole songs. Nil: not checked (also for IDs kept by 0.29).
        var isGood: Bool?
    }

    private struct RequestFailed: LocalizedError {
        let errorDescription: String?
    }

    /// `ResolvedStream.source` of these links.
    static let sourceName = "direct"
    /// Songs load the 0.28.0 way: YouTubeKit only, 15 s for a silent link. Switch on the debug screen.
    static let oldPlaybackKey = "debug.oldPlayback"
    static var isOn: Bool { !UserDefaults.standard.bool(forKey: oldPlaybackKey) }
    /// Checks a visitor ID when no song is in the queue yet.
    private static let checkSong = "5HMBniu9Evg"
    /// A bot check with an ID younger than this isn't the ID's fault: a new one won't help.
    private static let visitorTrust: TimeInterval = 60 * 60
    private static let visitorKey = "youtubeVisitor"
    private static let visitorLife: TimeInterval = 24 * 60 * 60
    private static let requestTimeout: TimeInterval = 4
    private static let checkTimeout: TimeInterval = 1.5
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
    private var notes: [String] = []

    init() {
        visitor = UserDefaults.standard.data(forKey: Self.visitorKey)
            .flatMap { try? JSONDecoder().decode(Visitor.self, from: $0) }
    }

    /// What happened with visitor IDs since the last call, for the debug screen.
    func takeNotes() -> [String] {
        defer { notes = [] }
        return notes
    }

    /// Opens the connection to YouTube and gets a checked visitor ID, so the first tap doesn't wait for them.
    func warmUp(song: String?) async {
        if let warmedAt, Date().timeIntervalSince(warmedAt) < Self.warmUpSpacing { return }
        warmedAt = Date()
        do {
            if freshVisitor?.isGood != true {
                _ = try await currentVisitor(checkedWith: song ?? Self.checkSong)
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
            var visitor = try await currentVisitor(checkedWith: videoID)
            var answer = try await ask(videoID, as: visitor)
            if case .botCheck = answer, Date().timeIntervalSince(visitor.at) > Self.visitorTrust {
                // The visitor ID may be too old or from another network: once more with a new one.
                forget(visitor)
                visitor = try await currentVisitor(checkedWith: videoID)
                answer = try await ask(videoID, as: visitor)
            }
            switch answer {
            case let .audio(audio):
                return .stream(Self.resolved(audio, ms: (clock.now - start).milliseconds, before: before))
            case let .notPlayable(reason):
                // The song's fault, not the direct way's. YouTubeKit asks more clients and names the reason.
                return .unavailable(reason)
            case let .botCheck(reason):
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

    /// A direct link never got going, or YouTube refused it (then the visitor ID goes too).
    func linkFailed(refused: Bool = false) {
        gate.failed(at: Date())
        if refused, let visitor {
            notes.append("Visitor ID dropped: its link was refused (\(visitor.isGood == true ? "checked" : "not checked"))")
            forget(visitor)
        }
    }

    // MARK: Requests

    private func ask(_ videoID: String, as visitor: Visitor) async throws -> DirectLink.Answer {
        let data = try await post("player", body: DirectLink.playerBody(videoID: videoID), visitorID: visitor.id)
        return DirectLink.answer(from: data, videoID: videoID)
    }

    private var freshVisitor: Visitor? {
        visitor.flatMap { Date().timeIntervalSince($0.at) < Self.visitorLife ? $0 : nil }
    }

    /// The kept visitor ID once it is known to be good, or a new one, checked with `videoID`. If the
    /// check can't tell, the ID is used unchecked. Callers at the same time share one search.
    private func currentVisitor(checkedWith videoID: String) async throws -> Visitor {
        if let freshVisitor, freshVisitor.isGood == true { return freshVisitor }
        if let visitorTask { return try await visitorTask.value }
        let kept = freshVisitor
        let task = Task { try await self.findVisitor(startingWith: kept, videoID: videoID) }
        visitorTask = task
        defer { visitorTask = nil }
        let new = try await task.value
        visitor = new
        UserDefaults.standard.set(try? JSONEncoder().encode(new), forKey: Self.visitorKey)
        return new
    }

    private func findVisitor(startingWith kept: Visitor?, videoID: String) async throws -> Visitor {
        let start = ContinuousClock.now
        var candidate = kept
        for number in 1...VisitorCheck.maxTries {
            var visitor: Visitor
            if let candidate { visitor = candidate } else { visitor = try await newVisitor() }
            let kind = try await check(visitor, videoID: videoID)
            if kind != .limited {
                if kind == .good { visitor.isGood = true }
                notes.append(String(format: "Visitor ID %@ (number %d, %.0f ms)", kind.rawValue, number,
                                    (ContinuousClock.now - start).milliseconds))
                return visitor
            }
            candidate = nil
        }
        notes.append("Only limited visitor IDs in \(VisitorCheck.maxTries) tries")
        throw RequestFailed(errorDescription: "only limited visitor IDs")
    }

    private func newVisitor() async throws -> Visitor {
        let data = try await post("visitor_id", body: DirectLink.visitorBody(), visitorID: nil)
        guard let id = DirectLink.visitorID(from: data) else {
            throw RequestFailed(errorDescription: "no visitor ID in the answer")
        }
        return Visitor(id: id, at: Date())
    }

    /// Asks for the last two bytes of a song with a link made for `visitor`.
    private func check(_ visitor: Visitor, videoID: String) async throws -> VisitorCheck.Kind {
        guard case let .audio(audio) = try await ask(videoID, as: visitor),
              let range = VisitorCheck.range(fileLength: YouTubeKitResolver.queryValue("clen", in: audio.url).flatMap(Int.init))
        else { return .unknown }
        var request = URLRequest(url: audio.url, timeoutInterval: Self.checkTimeout)
        request.setValue(range, forHTTPHeaderField: "Range")
        request.setValue(DirectLink.userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (_, response) = try await session.data(for: request)
            return VisitorCheck.kind(status: (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            // An audio server that doesn't answer says nothing about the ID.
            return .unknown
        }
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
