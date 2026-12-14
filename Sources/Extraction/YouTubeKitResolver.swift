import Foundation
import YouTubeKit

/// Extracts on the phone only. `.local` is set explicitly so the library's
/// remote server is never used.
struct YouTubeKitResolver: StreamResolver {
    func audioStream(for videoID: String) async throws -> ResolvedStream {
        let clock = ContinuousClock()
        let video = YouTube(videoID: videoID, methods: [.local])

        let beforeFetch = MemoryProbe.read()
        let fetchStart = clock.now
        let streams: [YouTubeKit.Stream]
        do {
            streams = try await video.streams
        } catch YouTubeKitError.videoAgeRestricted {
            throw ResolverError.ageRestricted
        }
        let fetchEnd = clock.now
        let afterFetch = MemoryProbe.read()

        let audioOnly = streams.filterAudioOnly()
        let candidates = audioOnly.filter { $0.fileExtension == .m4a && $0.isNativelyPlayable }

        guard let stream = candidates.highestAudioBitrateStream() else {
            throw ResolverError.noPlayableAudio(totalStreams: streams.count, audioOnly: audioOnly.count)
        }
        // Some videos return 403 for a few seconds; this waits until the stream is served.
        try await stream.waitUntilAvailable()
        let waitEnd = clock.now
        let afterWait = MemoryProbe.read()

        return ResolvedStream(
            url: stream.url,
            codec: stream.audioCodec.map { String(describing: $0) } ?? stream.fileExtension.rawValue,
            bitrate: stream.averageBitrate ?? stream.bitrate,
            expiresAt: Self.expiry(of: stream.url),
            duration: Self.queryValue("dur", in: stream.url).flatMap(Double.init),
            timing: ExtractTiming(
                fetchMs: (fetchEnd - fetchStart).milliseconds,
                waitMs: (waitEnd - fetchEnd).milliseconds,
                beforeFetch: beforeFetch,
                afterFetch: afterFetch,
                afterWait: afterWait
            )
        )
    }

    private static func expiry(of url: URL) -> Date? {
        guard let seconds = queryValue("expire", in: url).flatMap(TimeInterval.init) else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    private static func queryValue(_ name: String, in url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }
}
