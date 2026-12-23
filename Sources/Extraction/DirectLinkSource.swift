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

    /// YouTube's answer about a song, and the connection it came over.
    private struct Reply: Sendable {
        let answer: DirectLink.Answer
        let session: URLSession
        /// "HTTP/3", or "HTTP/3 after a bot check".
        var route: String

        var isBotCheck: Bool {
            if case .botCheck = answer { return true }
            return false
        }
    }

    private struct RequestFailed: LocalizedError {
        let errorDescription: String?
    }

    /// `ResolvedStream.source` of these links.
    static let sourceName = "direct"
    /// Checks a visitor ID when no song is in the queue yet.
    private static let checkSong = "5HMBniu9Evg"
    /// After bot checks on every connection, an ID older than this is replaced for the next song.
    private static let visitorTrust: TimeInterval = 60 * 60
    private static let visitorKey = "youtubeVisitor"
    private static let visitorLife: TimeInterval = 24 * 60 * 60
    private static let requestTimeout: TimeInterval = 4
    private static let checkTimeout: TimeInterval = 1.5
    /// A server that takes longer for the first few hundred bytes gets replaced. A slow VPN needs about 0.5 s.
    private static let indexTimeout: TimeInterval = 2
    /// Coming back to the app within this time doesn't open the connection again.
    private static let warmUpSpacing: TimeInterval = 60
    private static let host = "https://www.youtube.com"

    /// A replaced session closes after this, when no request can still be about to start on it.
    private static let oldSessionLife: Duration = .seconds(30)

    /// Requests on one session share a connection, so a new session means a new connection.
    private var session = DirectLinkSource.makeSession()

    /// No cookies: YouTubeKit's requests leave cookies of another visitor in the shared session.
    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = DirectLinkSource.requestTimeout
        configuration.timeoutIntervalForResource = DirectLinkSource.requestTimeout
        return URLSession(configuration: configuration)
    }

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
                _ = try await session.data(for: Self.request(url))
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
            var reply = try await ask(videoID, as: visitor)
            var (index, took) = try await self.index(of: reply.answer)
            if index == .refused || index == .silent {
                notes.append("\(videoID): audio server \(index == .refused ? "refused the link" : "silent"), getting another link")
                if index == .refused {
                    forget(visitor)
                    visitor = try await currentVisitor(checkedWith: videoID)
                }
                reply = try await ask(videoID, as: visitor)
                (index, took) = try await self.index(of: reply.answer, overHTTP3: false)
            }
            switch reply.answer {
            case let .audio(audio):
                return .stream(Self.resolved(audio, index: index, route: reply.route + took,
                                             ms: (clock.now - start).milliseconds, before: before))
            case let .notPlayable(reason):
                // The song's fault, not the direct way's. YouTubeKit asks more clients and names the reason.
                return .unavailable(reason)
            case let .botCheck(reason):
                gate.failed(at: Date())
                if Date().timeIntervalSince(visitor.at) > Self.visitorTrust { forget(visitor) }
                return .unavailable("\(reason), \(reply.route)")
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

    enum Ahead: Sendable {
        case stream(ResolvedStream)
        case botCheck
        case nothing(String)
    }

    /// A link for a song that isn't tapped yet. One careful try: no new connections after a bot
    /// check, and a failure doesn't count against the direct way.
    func streamAhead(for videoID: String) async -> Ahead {
        guard gate.isOpen(at: Date()) else { return .nothing("the direct way is paused") }
        let start = ContinuousClock.now
        let before = MemoryProbe.read()
        do {
            let visitor = try await currentVisitor(checkedWith: videoID)
            let reply = try await Self.ask(videoID, body: DirectLink.playerBody(videoID: videoID), visitorID: visitor.id, over: session)
            switch reply.answer {
            case let .audio(audio):
                let (index, took) = try await self.index(of: reply.answer)
                guard index != .refused, index != .silent else { return .nothing(index.text) }
                return .stream(Self.resolved(audio, index: index, route: reply.route + took,
                                             ms: (ContinuousClock.now - start).milliseconds, before: before))
            case .botCheck: return .botCheck
            case let .notPlayable(reason), let .noLink(reason): return .nothing(reason)
            }
        } catch {
            return .nothing(error.localizedDescription)
        }
    }

    /// The loudness of a song that is saved on the phone (0.44.0): its file doesn't say it. One careful
    /// try, as for a link ahead.
    func loudness(of videoID: String) async -> Double? {
        guard gate.isOpen(at: Date()), let visitor = try? await currentVisitor(checkedWith: videoID),
              let body = try? DirectLink.playerBody(videoID: videoID),
              let reply = try? await Self.ask(videoID, body: body, visitorID: visitor.id, over: session),
              case let .audio(audio) = reply.answer else { return nil }
        return audio.loudness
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

    /// Asks for a song's link. YouTube sends the bot check to some connections whatever they ask
    /// (22 Dec 2026), so after one the same question goes out over new connections. The one that
    /// gets through is kept for the next songs.
    private func ask(_ videoID: String, as visitor: Visitor) async throws -> Reply {
        let body = try DirectLink.playerBody(videoID: videoID)
        let first = try await Self.ask(videoID, body: body, visitorID: visitor.id, over: session)
        guard first.isBotCheck else { return first }

        let start = ContinuousClock.now
        let sessions = (0..<ConnectionRace.total).map { _ in Self.makeSession() }
        let winner = await ConnectionRace.first { number in
            try? await Self.ask(videoID, body: body, visitorID: visitor.id, over: sessions[number])
        } isAccepted: { !$0.isBotCheck }
        // Every request of the race has ended here.
        for session in sessions where session !== winner?.answer.session { session.invalidateAndCancel() }
        guard let winner else {
            try Task.checkCancellation()
            notes.append("Bot check over \(first.route), also on \(ConnectionRace.total) new connections")
            return Reply(answer: first.answer, session: first.session,
                         route: "\(first.route), also on \(ConnectionRace.total) new connections")
        }
        replaceSession(with: winner.answer.session)
        notes.append(String(format: "Bot check over %@, a new connection got through over %@ (%d tried, %.0f ms)",
                            first.route, winner.answer.route, winner.tried, (ContinuousClock.now - start).milliseconds))
        var reply = winner.answer
        reply.route += " after a bot check"
        return reply
    }

    private static func ask(_ videoID: String, body: Data, visitorID: String, over session: URLSession) async throws -> Reply {
        let (data, connection) = try await post("player", body: body, visitorID: visitorID, over: session)
        return Reply(answer: DirectLink.answer(from: data, videoID: videoID), session: session, route: connection)
    }

    private func replaceSession(with new: URLSession) {
        let old = session
        session = new
        Task {
            // Starting a request on a closed session crashes, and another song may be about to.
            try? await Task.sleep(for: Self.oldSessionLife)
            old.finishTasksAndInvalidate()
        }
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
        let (data, _) = try await Self.post("visitor_id", body: DirectLink.visitorBody(), visitorID: nil, over: session)
        guard let id = DirectLink.visitorID(from: data) else {
            throw RequestFailed(errorDescription: "no visitor ID in the answer")
        }
        return Visitor(id: id, at: Date())
    }

    /// Asks for the last two bytes of a song with a link made for `visitor`.
    private func check(_ visitor: Visitor, videoID: String) async throws -> VisitorCheck.Kind {
        guard case let .audio(audio) = try await ask(videoID, as: visitor).answer,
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

    private enum FileIndex: Equatable {
        case pieces(PieceList)
        /// The server didn't answer in time.
        case silent
        case refused
        /// No index, or one that can't be read: AVPlayer gets the whole file.
        case unusable

        var text: String {
            switch self {
            case let .pieces(list): "\(list.pieces.count) pieces"
            case .silent: "whole file, server silent"
            case .refused: "whole file, index refused"
            case .unusable: "whole file, no index"
            }
        }
    }

    /// Reads the index of the song's pieces, which also shows that its server answers.
    /// HTTP/3 saves a round trip on the new connection this needs (measured 22 Dec 2026: about a third).
    /// Also says how long it took.
    private func index(of answer: DirectLink.Answer, overHTTP3: Bool = true) async throws -> (FileIndex, String) {
        guard case let .audio(audio) = answer, let end = audio.indexEnd,
              let length = YouTubeKitResolver.queryValue("clen", in: audio.url).flatMap(Int.init) else { return (.unusable, "") }
        var request = URLRequest(url: audio.url, timeoutInterval: Self.indexTimeout)
        request.assumesHTTP3Capable = overHTTP3
        request.setValue("bytes=0-\(end)", forHTTPHeaderField: "Range")
        request.setValue(DirectLink.userAgent, forHTTPHeaderField: "User-Agent")
        let probe = ConnectionProbe()
        let start = ContinuousClock.now
        do {
            let (data, response) = try await session.data(for: request, delegate: probe)
            let took = String(format: ", index %.0f ms over %@", (ContinuousClock.now - start).milliseconds,
                              ConnectionRace.name(of: probe.networkProtocol))
            switch (response as? HTTPURLResponse)?.statusCode {
            case 206:
                guard let list = PieceList(start: data, fileLength: length) else { return (.unusable, took) }
                return (.pieces(list), took)
            case 403: return (.refused, took)
            default: return (.unusable, took)
            }
        } catch {
            try Task.checkCancellation()
            return ((error as? URLError)?.code == .timedOut ? .silent : .unusable, "")
        }
    }

    /// Only if it is still the kept one: another song may have replaced it already.
    private func forget(_ old: Visitor) {
        guard visitor?.id == old.id else { return }
        visitor = nil
        UserDefaults.standard.removeObject(forKey: Self.visitorKey)
    }

    /// YouTube hasn't been seen sending the bot check over HTTP/3 (0 of 570 connections on mobile
    /// data, against about 3 in 100 for older kinds). iOS may still pick an older kind.
    private static func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.assumesHTTP3Capable = true
        return request
    }

    /// The answer, and the kind of connection it came over.
    private static func post(_ endpoint: String, body: Data, visitorID: String?,
                             over session: URLSession) async throws -> (Data, String) {
        guard let url = URL(string: "\(host)/youtubei/v1/\(endpoint)?prettyPrint=false") else {
            throw URLError(.badURL)
        }
        var request = Self.request(url)
        request.httpMethod = "POST"
        request.httpBody = body
        for (name, value) in DirectLink.headers { request.setValue(value, forHTTPHeaderField: name) }
        if let visitorID { request.setValue(visitorID, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        let probe = ConnectionProbe()
        let (data, response) = try await session.data(for: request, delegate: probe)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw RequestFailed(errorDescription: "\(endpoint): HTTP \(status)") }
        return (data, ConnectionRace.name(of: probe.networkProtocol))
    }

    private static func resolved(_ audio: DirectLink.Audio, index: FileIndex, route: String, ms: Double,
                                 before: MemoryProbe.Reading?) -> ResolvedStream {
        var pieces: PieceList?
        if case let .pieces(list) = index { pieces = list }
        let after = MemoryProbe.read()
        let timing = ExtractTiming(
            fetchMs: ms, waitMs: 0, beforeFetch: before, afterFetch: after, afterWait: after,
            chosenItag: audio.itag, chosenSource: sourceName, chosenAdWait: nil,
            clients: ["direct request as visionOS: OK over \(route), \(index.text)"]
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
            fallbacks: [],
            pieces: pieces,
            loudness: audio.loudness
        )
    }
}
