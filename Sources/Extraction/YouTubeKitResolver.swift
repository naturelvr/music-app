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
            // Every client's streams, so the one YouTube serves first can be chosen.
            streams = try await video.allStreams
        } catch {
            throw await Self.classify(error, video: video)
        }
        let fetchEnd = clock.now
        let afterFetch = MemoryProbe.read()

        let audioOnly = streams.filterAudioOnly()
        let candidates = audioOnly.filter { $0.fileExtension == .m4a && $0.isNativelyPlayable }

        // Best stream per client, then the one available first (no preroll ad wait), then higher bitrate.
        let perClient = Dictionary(grouping: candidates) { $0.source ?? "?" }
            .values
            .compactMap { $0.highestAudioBitrateStream() }
            .sorted { a, b in
                if a.availableAt != b.availableAt { return a.availableAt < b.availableAt }
                return (a.averageBitrate ?? a.bitrate ?? 0) > (b.averageBitrate ?? b.bitrate ?? 0)
            }
        guard let stream = perClient.first else {
            throw ResolverError.noPlayableAudio(totalStreams: streams.count, audioOnly: audioOnly.count)
        }
        // Links with a preroll ad answer 403 until it could have been skipped; this waits until then.
        try await stream.waitUntilAvailable()
        let waitEnd = clock.now
        let afterWait = MemoryProbe.read()

        let timing = ExtractTiming(
            fetchMs: (fetchEnd - fetchStart).milliseconds,
            waitMs: (waitEnd - fetchEnd).milliseconds,
            beforeFetch: beforeFetch,
            afterFetch: afterFetch,
            afterWait: afterWait,
            // ITag's number isn't public; the URL always carries it.
            chosenItag: Self.queryValue("itag", in: stream.url).flatMap(Int.init),
            chosenSource: stream.source,
            chosenAdWait: video.playabilityReports.last { $0.source == stream.source }?.prerollWait,
            clients: video.playabilityReports.map(Self.describe)
        )
        let fallbacks = perClient.dropFirst().map { Self.resolved($0, fallbacks: [], timing: nil) }
        return Self.resolved(stream, fallbacks: fallbacks, timing: timing)
    }

    private static func resolved(_ stream: YouTubeKit.Stream, fallbacks: [ResolvedStream], timing: ExtractTiming?) -> ResolvedStream {
        ResolvedStream(
            url: stream.url,
            codec: stream.audioCodec.map { String(describing: $0) } ?? stream.fileExtension.rawValue,
            bitrate: stream.averageBitrate ?? stream.bitrate,
            expiresAt: expiry(of: stream.url),
            duration: queryValue("dur", in: stream.url).flatMap(Double.init),
            timing: timing,
            source: stream.source,
            availableAt: stream.availableAt,
            fallbacks: fallbacks
        )
    }

    // MARK: Classifying failures
    // YouTubeKit throws `videoAgeRestricted` whenever no client returned streams
    // (its last fallback, WEB_CREATOR, always asks to sign in). So the error name is
    // not trusted: the per-client reasons decide.

    private static let agePhrases = ["age-restricted", "age restricted", "confirm your age", "inappropriate for some users"]

    private static func classify(_ error: any Error, video: YouTube) async -> any Error {
        // Network problems and cancellation pass through unchanged.
        if error is CancellationError || error is URLError { return error }
        if (error as NSError).domain == NSURLErrorDomain { return error }

        let reports = video.playabilityReports
        let lines = reports.map(describe)
        let texts = reports.flatMap { [$0.reason, $0.subreason].compactMap { $0 } }

        if let bot = texts.first(where: { $0.localizedCaseInsensitiveContains("not a bot") }) {
            return ResolverError.refused(.botCheck, reason: bot, reports: lines)
        }
        // The watch page is already loaded at this point, so this makes no request.
        let ageTagged = (try? await video.ageRestricted) ?? false
        if let age = texts.first(where: { text in agePhrases.contains { text.localizedCaseInsensitiveContains($0) } }) {
            return ResolverError.refused(.ageRestricted, reason: age, reports: lines)
        }
        if ageTagged {
            return ResolverError.refused(.ageRestricted, reason: "watch page has the age-restriction tag", reports: lines)
        }

        let refusedStatuses: Set<String> = ["UNPLAYABLE", "ERROR", "LOGIN_REQUIRED"]
        let clientRefusals = reports.filter { $0.source != "webCreator" && refusedStatuses.contains($0.status ?? "") }
        let anyStreams = reports.contains { $0.hasStreams }
        let knownPermanent: Bool = {
            guard let kitError = error as? YouTubeKitError else { return false }
            switch kitError {
            case .videoUnavailable, .videoPrivate, .membersOnly, .videoRegionBlocked, .recordingUnavailable: return true
            default: return false
            }
        }()
        if knownPermanent || (!clientRefusals.isEmpty && !anyStreams) {
            let reason = clientRefusals.compactMap { $0.subreason ?? $0.reason }.first
                ?? texts.first
                ?? String(describing: error)
            return ResolverError.refused(.unavailable, reason: reason, reports: lines)
        }
        return ResolverError.failed(String(describing: error), reports: lines)
    }

    private static func describe(_ report: PlayabilityReport) -> String {
        if let requestError = report.requestError {
            let ms = report.responseMs.map { " after \($0) ms" } ?? ""
            return "\(report.source): request failed\(ms) (\(requestError))"
        }
        var line = "\(report.source): \(report.status ?? "?")"
        if let reason = report.reason, !reason.isEmpty { line += " \"\(reason)\"" }
        if let sub = report.subreason, !sub.isEmpty { line += " (\(sub))" }
        if report.hasStreams { line += " +streams" }
        if let ms = report.responseMs { line += " \(ms) ms" }
        if report.prerollAdCount > 0 || report.prerollWait > 0 {
            line += String(format: " · %ld ad%@, wait %.1f s", report.prerollAdCount, report.prerollAdCount == 1 ? "" : "s", report.prerollWait)
        } else if report.hasStreams {
            line += " · no ads"
        }
        if !report.itags.isEmpty { line += " · itags " + report.itags.map(String.init).joined(separator: " ") }
        return line
    }

    private static func expiry(of url: URL) -> Date? {
        guard let seconds = queryValue("expire", in: url).flatMap(TimeInterval.init) else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    private static func queryValue(_ name: String, in url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }
}
