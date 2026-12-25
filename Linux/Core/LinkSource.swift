import Foundation

/// Gets a song's audio link with the iPhone app's own requests and rules (`DirectLink`, `VisitorCheck`).
/// Unlike there, a bot check ends it: nothing is asked again until Nikola presses Try again.
actor LinkSource {
    struct Link: Sendable {
        let url: URL
        let loudness: Double?
        let expiresAt: Date
    }

    enum Failure: Error {
        case botCheck
        case ageRestricted
        /// YouTube says this song can't be played.
        case unavailable(String)
        case network(String)
        case other(String)
    }

    private struct Visitor: Codable {
        let id: String
        let at: Date
        var isGood: Bool?
    }

    private static let host = "https://www.youtube.com"
    private static let visitorLife: TimeInterval = 24 * 60 * 60
    /// After a bot check, an ID older than this is replaced for the next song.
    private static let visitorTrust: TimeInterval = 60 * 60
    private static let requestTimeout: TimeInterval = 4
    private static let checkTimeout: TimeInterval = 1.5
    /// A link that runs out sooner isn't used any more.
    private static let spareTime: TimeInterval = 10 * 60

    private let file: URL
    private var session = LinkSource.makeSession()
    private var visitor: Visitor?
    private var visitorTask: Task<(Visitor, DirectLink.Answer?), any Error>?
    private var links: [String: Link] = [:]
    /// After a bot check no links are asked for ahead of time, until a song plays again.
    private var isRefused = false

    init(folder: URL) {
        file = folder.appending(path: "visitor.json")
        visitor = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Visitor.self, from: $0) }
    }

    /// No cookies and nothing on the disk.
    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = requestTimeout
        configuration.timeoutIntervalForResource = requestTimeout
        return URLSession(configuration: configuration)
    }

    func link(for videoID: String) async throws(Failure) -> Link {
        if let link = links[videoID], link.expiresAt.timeIntervalSinceNow > Self.spareTime { return link }
        do {
            return try await ask(for: videoID)
        } catch .network(let reason) {
            // Another song was chosen meanwhile.
            if Task.isCancelled { throw .network(reason) }
            // A connection that broke, not a refusal: once more.
            Log.write("link: \(reason), once more")
            return try await ask(for: videoID)
        }
    }

    /// For the song that comes next: one careful try, and none after a bot check.
    func linkAhead(for videoID: String) async -> Link? {
        guard !isRefused else { return nil }
        return try? await link(for: videoID)
    }

    /// The song made sound.
    func played() { isRefused = false }

    /// The audio server didn't take the link.
    func drop(_ videoID: String, refused: Bool) {
        links[videoID] = nil
        if refused { forget() }
    }

    /// Before Try again: the network may be another one now, so its old connections are left behind.
    func freshConnection() {
        session = Self.makeSession()
    }

    // MARK: Requests

    private func ask(for videoID: String) async throws(Failure) -> Link {
        let start = ContinuousClock.now
        do {
            let (visitor, checked) = try await currentVisitor(checkedWith: videoID)
            let answer: DirectLink.Answer
            if let checked { answer = checked } else { answer = try await player(videoID, as: visitor) }
            switch answer {
            case let .audio(audio):
                let expiry = Self.value("expire", in: audio.url).map { Date(timeIntervalSince1970: $0) }
                let link = Link(url: audio.url, loudness: audio.loudness, expiresAt: expiry ?? Date().addingTimeInterval(3600))
                links[videoID] = link
                Log.write(String(format: "link %@: itag %d, %.0f ms", videoID, audio.itag, (ContinuousClock.now - start).milliseconds))
                return link
            case let .botCheck(reason):
                Log.write("link \(videoID): bot check, \(reason)")
                isRefused = true
                if -visitor.at.timeIntervalSinceNow > Self.visitorTrust { forget() }
                throw Failure.botCheck
            case let .notPlayable(reason):
                Log.write("link \(videoID): \(reason)")
                throw reason.lowercased().contains("age") && reason.lowercased().contains("confirm")
                    ? Failure.ageRestricted : Failure.unavailable(reason)
            case let .noLink(reason):
                throw Failure.other(reason)
            }
        } catch let failure as Failure {
            throw failure
        } catch {
            throw .network(error.localizedDescription)
        }
    }

    private func player(_ videoID: String, as visitor: Visitor) async throws -> DirectLink.Answer {
        DirectLink.answer(from: try await post("player", body: DirectLink.playerBody(videoID: videoID), visitorID: visitor.id),
                          videoID: videoID)
    }

    private func post(_ endpoint: String, body: Data, visitorID: String?) async throws -> Data {
        guard let url = URL(string: "\(Self.host)/youtubei/v1/\(endpoint)?prettyPrint=false") else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        for (name, value) in DirectLink.headers { request.setValue(value, forHTTPHeaderField: name) }
        if let visitorID { request.setValue(visitorID, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            if status == 403 || status == 429 { throw Failure.botCheck }
            throw Failure.other("\(endpoint): HTTP \(status)")
        }
        return data
    }

    // MARK: Visitor ID

    /// The kept visitor ID, or a new one that serves whole songs. A new one is checked with the song itself, whose
    /// answer then comes along.
    private func currentVisitor(checkedWith videoID: String) async throws -> (Visitor, DirectLink.Answer?) {
        let kept = visitor.flatMap { -$0.at.timeIntervalSinceNow < Self.visitorLife ? $0 : nil }
        if let kept, kept.isGood == true { return (kept, nil) }
        if let visitorTask { return (try await visitorTask.value.0, nil) }
        let task = Task { try await self.findVisitor(startingWith: kept, videoID: videoID) }
        visitorTask = task
        defer { visitorTask = nil }
        let found = try await task.value
        visitor = found.0
        if let data = try? JSONEncoder().encode(found.0) {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
        return found
    }

    private func findVisitor(startingWith kept: Visitor?, videoID: String) async throws -> (Visitor, DirectLink.Answer?) {
        var candidate = kept
        for number in 1...VisitorCheck.maxTries {
            var visitor: Visitor
            if let candidate { visitor = candidate } else { visitor = try await newVisitor() }
            candidate = nil
            let answer = try await player(videoID, as: visitor)
            let kind = await check(answer)
            Log.write("visitor ID \(number): \(kind.rawValue)")
            if kind == .limited { continue }
            if kind == .good { visitor.isGood = true }
            return (visitor, answer)
        }
        throw Failure.other("only limited visitor IDs")
    }

    private func newVisitor() async throws -> Visitor {
        guard let id = DirectLink.visitorID(from: try await post("visitor_id", body: DirectLink.visitorBody(), visitorID: nil)) else {
            throw Failure.other("no visitor ID in the answer")
        }
        return Visitor(id: id, at: Date())
    }

    /// Asks for the last two bytes of the song.
    private func check(_ answer: DirectLink.Answer) async -> VisitorCheck.Kind {
        guard case let .audio(audio) = answer, let range = VisitorCheck.range(fileLength: Self.value("clen", in: audio.url).map { Int($0) })
        else { return .unknown }
        var request = URLRequest(url: audio.url, timeoutInterval: Self.checkTimeout)
        request.setValue(range, forHTTPHeaderField: "Range")
        request.setValue(DirectLink.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (_, response) = try? await session.data(for: request) else { return .unknown }
        return VisitorCheck.kind(status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private func forget() {
        visitor = nil
        links = [:]
        try? FileManager.default.removeItem(at: file)
    }

    private static func value(_ name: String, in url: URL) -> Double? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value.flatMap(Double.init)
    }
}
