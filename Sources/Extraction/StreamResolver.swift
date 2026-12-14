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
    /// Where extraction time and memory went, for the debug screen.
    let timing: ExtractTiming?
}

struct ExtractTiming: Sendable, Equatable {
    /// Fetching pages and player responses and solving signatures.
    let fetchMs: Double
    /// Waiting until YouTube serves the stream (preroll ad period).
    let waitMs: Double
    let beforeFetch: MemoryProbe.Reading?
    let afterFetch: MemoryProbe.Reading?
    let afterWait: MemoryProbe.Reading?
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
    case noPlayableAudio(totalStreams: Int, audioOnly: Int)

    var errorDescription: String? {
        switch self {
        case let .noPlayableAudio(total, audioOnly):
            "No playable m4a audio stream (\(total) streams, \(audioOnly) audio-only)."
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
