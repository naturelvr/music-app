import AVFoundation
import Foundation
import Observation

/// Debug (0.29.1): why YouTube refuses some audio links. Gets links the way the app does and over a
/// fixed kind of address, then tries each link over both kinds and in the iPhone's player.
/// Records only the kind of address (IPv4 or IPv6), never the address itself.
@MainActor
@Observable
final class LinkTest {
    static let shared = LinkTest()

    private enum Outcome: Equatable {
        case plays, refused, other(String)

        var text: String {
            switch self {
            case .plays: "ok"
            case .refused: "REFUSED"
            case let .other(text): text
            }
        }
    }

    private struct Tally {
        var plays = 0
        var refused = 0
        var other = 0
    }

    private(set) var isRunning = false
    private(set) var progress = ""
    private(set) var lines: [String] = []

    /// Songs that were refused on 22 Dec, then songs that played.
    private static let songs = [
        "5HMBniu9Evg", "eP4eqhWc7sI", "QnxpHIl5Ynw", "fN0OmdJUl0I", "TdrL3QxjyVw",
        "qolmz4FlnZ0", "3-NTv0CdFCk", "o_1aF54DO60", "LOC6Gz0L1Hw", "khyduwR1Uyw",
    ]
    /// Only this many songs also try their fixed-address links in the player: it downloads fast.
    private static let playerSongs = 3
    private static let smallPiece = "bytes=0-65535"
    private static let largePiece = "bytes=0-2097151"
    private static let playerTimeout: Duration = .seconds(8)
    private static let api = "https://www.youtube.com/youtubei/v1/"

    private var tallies: [String: Tally] = [:]
    private var order: [String] = []

    func start() {
        guard !isRunning else { return }
        isRunning = true
        lines = []
        tallies = [:]
        order = []
        Task {
            await run()
            isRunning = false
            progress = ""
        }
    }

    // MARK: Steps

    private func run() async {
        let started = Date()
        let network = await NetworkProbe.describe()
        let interfaces = await Connectivity.signature()
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }

        progress = "Getting ready"
        var visitors: [IPFamily: String] = [:]
        var notes: [String] = []
        for family in IPFamily.allCases {
            do {
                visitors[family] = try await visitor(over: family)
            } catch {
                notes.append("\(family.rawValue) not usable: \(error.localizedDescription)")
            }
        }
        var appVisitor: String?
        do {
            appVisitor = DirectLink.visitorID(from: try await viaApp("visitor_id", DirectLink.visitorBody(), nil, session).data)
        } catch {
            notes.append("App request failed: \(error.localizedDescription)")
        }

        var details: [String] = []
        for (number, song) in Self.songs.enumerated() {
            progress = "Song \(number + 1) of \(Self.songs.count)"
            details.append(song)
            if let appVisitor { details += await testAppLink(song, visitor: appVisitor, session: session) }
            for family in IPFamily.allCases {
                guard let id = visitors[family] else { continue }
                details += await testFixedLink(song, family: family, visitor: id, inPlayer: number < Self.playerSongs)
            }
        }

        lines = ["Link test \(started.formatted(date: .abbreviated, time: .standard)), \(network), [\(interfaces)]"]
            + notes
            + order.map { name in
                let tally = tallies[name, default: Tally()]
                return "\(name): \(tally.plays) ok, \(tally.refused) refused" + (tally.other > 0 ? ", \(tally.other) other" : "")
            }
            + details
    }

    /// The link as the app gets it: iOS picks the address for the request, and again for the player.
    private func testAppLink(_ song: String, visitor: String, session: URLSession) async -> [String] {
        do {
            let (data, askedOver) = try await viaApp("player", DirectLink.playerBody(videoID: song), visitor, session)
            guard case let .audio(audio) = DirectLink.answer(from: data, videoID: song) else {
                return ["  as the app: \(DirectLink.answer(from: data, videoID: song))"]
            }
            let family = IPFamily(link: audio.url)
            let (outcome, playerFamily) = await play(audio.url)
            count("As the app, in the player", outcome)
            var line = "  as the app: asked over \(name(askedOver)), link for \(name(family)), "
                + "player \(outcome.text) (over \(name(playerFamily)))"
            if outcome != .plays, let family {
                let again = await fetch(audio.url, over: family, range: Self.smallPiece)
                count("Refused by the player, then over the link's own kind", again)
                line += ", then over \(family.rawValue) \(again.text)"
            }
            return [line]
        } catch {
            return ["  as the app: \(error.localizedDescription)"]
        }
    }

    private func testFixedLink(_ song: String, family: IPFamily, visitor: String, inPlayer: Bool) async -> [String] {
        let label = "\(family.rawValue) link"
        let other: IPFamily = family == .v4 ? .v6 : .v4
        do {
            let data = try await post("player", DirectLink.playerBody(videoID: song), visitor, over: family)
            guard case let .audio(audio) = DirectLink.answer(from: data, videoID: song) else {
                return ["  \(label): \(DirectLink.answer(from: data, videoID: song))"]
            }
            var parts = ["for \(name(IPFamily(link: audio.url)))"]
            func step(_ title: String, _ outcome: Outcome) {
                count("\(label), \(title)", outcome)
                parts.append("\(title) \(outcome.text)")
            }
            step("small piece over \(family.rawValue)", await fetch(audio.url, over: family, range: Self.smallPiece))
            step("large piece over \(family.rawValue)", await fetch(audio.url, over: family, range: Self.largePiece, headOnly: true))
            step("small piece over \(other.rawValue)", await fetch(audio.url, over: other, range: Self.smallPiece))
            // Whether a refusal spoils the link for the right address too.
            step("again over \(family.rawValue)", await fetch(audio.url, over: family, range: Self.smallPiece))
            if inPlayer {
                let (outcome, playerFamily) = await play(audio.url)
                step("in the player", outcome)
                parts.append("(over \(name(playerFamily)))")
            }
            return ["  \(label): " + parts.joined(separator: ", ")]
        } catch {
            return ["  \(label): \(error.localizedDescription)"]
        }
    }

    // MARK: Requests

    private func visitor(over family: IPFamily) async throws -> String {
        let data = try await post("visitor_id", DirectLink.visitorBody(), nil, over: family)
        guard let id = DirectLink.visitorID(from: data) else { throw ResolverError.failed("no visitor ID", reports: []) }
        return id
    }

    private func post(_ endpoint: String, _ body: Data, _ visitor: String?, over family: IPFamily) async throws -> Data {
        var headers = DirectLink.headers
        headers["X-Goog-Visitor-Id"] = visitor
        let answer = try await FamilyHTTP.send(try url(endpoint), over: family, method: "POST", headers: headers, body: body)
        guard answer.status == 200 else { throw ResolverError.failed("HTTP \(answer.status)", reports: []) }
        return answer.body
    }

    /// The same request through `URLSession`, with the kind of address iOS picked.
    private func viaApp(_ endpoint: String, _ body: Data, _ visitor: String?,
                        _ session: URLSession) async throws -> (data: Data, family: IPFamily?) {
        var request = URLRequest(url: try url(endpoint), timeoutInterval: 8)
        request.httpMethod = "POST"
        request.httpBody = body
        for (name, value) in DirectLink.headers { request.setValue(value, forHTTPHeaderField: name) }
        if let visitor { request.setValue(visitor, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        let watcher = AddressWatcher()
        let (data, _) = try await session.data(for: request, delegate: watcher)
        return (data, watcher.family)
    }

    private func url(_ endpoint: String) throws -> URL {
        guard let url = URL(string: "\(Self.api)\(endpoint)?prettyPrint=false") else { throw URLError(.badURL) }
        return url
    }

    private func fetch(_ url: URL, over family: IPFamily, range: String, headOnly: Bool = false) async -> Outcome {
        do {
            let answer = try await FamilyHTTP.send(url, over: family, headers: ["Range": range, "User-Agent": DirectLink.userAgent],
                                                   headOnly: headOnly)
            switch answer.status {
            case 200, 206: return .plays
            case 403: return .refused
            default: return .other("HTTP \(answer.status)")
            }
        } catch {
            return .other(error.localizedDescription)
        }
    }

    /// Loads the link in a silent, paused player of its own, only until it is ready or fails.
    private func play(_ url: URL) async -> (Outcome, IPFamily?) {
        let item = AVPlayerItem(url: url)
        let player = AVPlayer()
        player.isMuted = true
        player.replaceCurrentItem(with: item)
        defer { player.replaceCurrentItem(with: nil) }
        let end = ContinuousClock.now + Self.playerTimeout
        while item.status == .unknown, ContinuousClock.now < end {
            try? await Task.sleep(for: .milliseconds(50))
        }
        let family = LinkTransfer.read(item).serverFamily
        switch item.status {
        case .readyToPlay: return (.plays, family)
        case .failed:
            if let error = item.error, Player.isRefusedLink(error) { return (.refused, family) }
            return (.other(item.error?.localizedDescription ?? "failed"), family)
        default: return (.other("no answer in 8 s"), family)
        }
    }

    // MARK: Counting

    private func count(_ name: String, _ outcome: Outcome) {
        if tallies[name] == nil { order.append(name) }
        switch outcome {
        case .plays: tallies[name, default: Tally()].plays += 1
        case .refused: tallies[name, default: Tally()].refused += 1
        case .other: tallies[name, default: Tally()].other += 1
        }
    }

    private func name(_ family: IPFamily?) -> String { family?.rawValue ?? "?" }
}

/// Notes which kind of address a `URLSession` request went to.
private final class AddressWatcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var seen: IPFamily?

    var family: IPFamily? { lock.withLock { seen } }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        let address = metrics.transactionMetrics.last?.remoteAddress
        lock.withLock { seen = address.flatMap(IPFamily.init(address:)) }
    }
}
