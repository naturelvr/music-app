import Foundation

/// A playable audio stream for one video. The rest of the app only sees this,
/// never the extraction library, so the extractor can be replaced.
struct ResolvedStream: Sendable, Equatable {
    let url: URL
    /// Codec as reported by the extractor, e.g. "mp4a(version: \"40.2\")".
    let codec: String
    /// Bits per second, if known.
    let bitrate: Int?
    /// When the stream URL stops working, read from its `expire` parameter.
    let expiresAt: Date?
    /// The song's real length in seconds, from the URL's `dur` parameter.
    /// AVPlayer reports about twice the real length for YouTube's m4a audio.
    let duration: Double?
    /// Where extraction time and memory went, for the debug screen.
    let timing: ExtractTiming?
    /// The client whose response the link came from, e.g. "visionOS".
    let source: String?
    /// YouTube serves the link from this time on (preroll ad period); requesting it earlier can fail.
    let availableAt: Date
    /// Links from other clients of the same extraction, best first, not yet waited for.
    /// Used if this link fails to start or download.
    let fallbacks: [ResolvedStream]
    /// The pieces of the file, for a quick start. Nil: AVPlayer gets the whole file.
    var pieces: PieceList?
    /// dB above YouTube's level (`EvenVolume`). Nil: not known, as with YouTubeKit's links.
    var loudness: Double?

    /// Saved on the phone (`SavedSongs`): no link, no network.
    var isSaved: Bool { url.isFileURL }

    var isDirect: Bool { source == DirectLinkSource.sourceName }

    /// This stream with other fallbacks, e.g. when it is promoted from a fallback.
    func withFallbacks(_ fallbacks: [ResolvedStream]) -> ResolvedStream {
        ResolvedStream(url: url, codec: codec, bitrate: bitrate, expiresAt: expiresAt, duration: duration,
                       timing: timing, source: source, availableAt: availableAt, fallbacks: fallbacks, pieces: pieces, loudness: loudness)
    }
}

struct ExtractTiming: Sendable, Equatable {
    /// Fetching pages and player responses and solving signatures.
    let fetchMs: Double
    /// Waiting until YouTube serves the stream (preroll ad period).
    let waitMs: Double
    let beforeFetch: MemoryProbe.Reading?
    let afterFetch: MemoryProbe.Reading?
    let afterWait: MemoryProbe.Reading?
    /// Itag of the chosen stream and the client whose response it came from.
    let chosenItag: Int?
    let chosenSource: String?
    /// Preroll wait of the chosen stream's response, in seconds (counted from when it arrived).
    let chosenAdWait: Double?
    /// One line per client: status, response time, preroll ads, itags.
    let clients: [String]
}

extension Duration {
    var milliseconds: Double {
        Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15
    }
}

protocol StreamResolver: Sendable {
    func audioStream(for videoID: String) async throws -> ResolvedStream
}

enum ResolverError: LocalizedError {
    /// Why YouTube refused a video, read from what its clients said.
    enum Refusal: Equatable {
        /// A client's reason says "confirm you're not a bot".
        case botCheck
        /// A reason mentions age, or the watch page carries the age-restriction tag.
        case ageRestricted
        /// Unavailable, private, members-only or otherwise not playable here.
        case unavailable
    }

    case noPlayableAudio(totalStreams: Int, audioOnly: Int)
    /// `reason` is YouTube's own text; `reports` has one line per client for the log.
    case refused(Refusal, reason: String, reports: [String])
    /// Extraction failed for another reason; `reports` says what each client answered.
    case failed(String, reports: [String])
    /// No request was made: the app is backing off after a bot check.
    case backingOff(until: Date)

    var errorDescription: String? {
        switch self {
        case let .noPlayableAudio(total, audioOnly):
            "No playable m4a audio stream (\(total) streams, \(audioOnly) audio-only)."
        case let .refused(.botCheck, reason, _):
            "Bot check: \(reason)"
        case let .refused(.ageRestricted, reason, _):
            "Age-restricted: \(reason)"
        case let .refused(.unavailable, reason, _):
            "Not available: \(reason)"
        case let .failed(message, _):
            message
        case let .backingOff(until):
            "Backing off after a bot check until \(until.formatted(date: .omitted, time: .shortened))."
        }
    }

    var refusal: Refusal? {
        if case let .refused(refusal, _, _) = self { return refusal }
        return nil
    }

    var reports: [String] {
        switch self {
        case let .refused(_, _, reports), let .failed(_, reports): reports
        default: []
        }
    }

    /// Permanent for this song: trying again can't help.
    var isPermanent: Bool { refusal == .ageRestricted || refusal == .unavailable }

    /// A few words for the bar and the queue.
    var shortLabel: String? {
        switch self {
        case .refused(.botCheck, _, _): "Bot check"
        case .refused(.ageRestricted, _, _): "Age-restricted, can't play"
        case .refused(.unavailable, _, _): "Not available"
        case .backingOff: "Paused after bot check"
        default: nil
        }
    }
}

struct TimeoutError: LocalizedError {
    let what: String
    let seconds: Double

    var errorDescription: String? {
        "\(what) took longer than \(Int(seconds)) s."
    }
}

/// Runs `operation`, throwing `TimeoutError` if it doesn't finish in time.
func withTimeout<T: Sendable>(
    _ seconds: Double,
    what: String,
    _ operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await operation() }
        group.addTask {
            try await Task.sleep(for: .seconds(seconds))
            throw TimeoutError(what: what, seconds: seconds)
        }
        defer { group.cancelAll() }
        guard let result = try await group.next() else { throw CancellationError() }
        return result
    }
}
