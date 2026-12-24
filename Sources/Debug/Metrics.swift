import Darwin
import Foundation
import Observation
import UIKit

/// Numbers for the hidden debug screen. Nothing here runs in the background:
/// values are recorded when events happen, and memory is read on demand.
@MainActor
@Observable
final class Metrics {
    struct TapToSound: Identifiable {
        let id = UUID()
        let videoID: String
        let resolveMs: Double
        let bufferMs: Double
        let extract: ExtractTiming?
        let buffer: BufferSummary?
        /// Attempts from the tap to sound, counting failed links and retries; the timings above include them all.
        let attempts: Int
        let isSaved: Bool
        var totalMs: Double { resolveMs + bufferMs }
        /// The link was there before the tap; `extract` then describes that earlier fetch.
        var wasPrepared: Bool { resolveMs < 50 }
    }

    struct BatteryTest {
        let startedAt: Date
        let startLevel: Float
        var endedAt: Date?
        var endLevel: Float?
        var unpluggedThroughout: Bool
        var peakMemoryMB: Double?

        var hours: Double? { endedAt.map { $0.timeIntervalSince(startedAt) / 3600 } }
        var percentPerHour: Double? {
            guard let hours, hours > 0, let endLevel else { return nil }
            return Double(startLevel - endLevel) * 100 / hours
        }
    }

    /// Process start to first screen, in ms.
    private(set) var launchMs: Double?
    /// iOS can start the process early ("prewarm"), which inflates launch time.
    private(set) var launchWasPrewarmed = false
    /// Newest first, at most 20.
    private(set) var tapToSound: [TapToSound] = []
    private(set) var battery: BatteryTest?
    /// Last search that went to the network (cache hits are not recorded).
    private(set) var lastSearch: (query: String, timing: SearchTiming, count: Int)?
    /// Response details of the last search that reached the network (or failed).
    private(set) var lastSearchDetail: String?
    /// How songs ended, newest first, at most 20: where AVPlayer was and how long it played.
    private(set) var endings: [String] = []
    /// Every stream resolve, newest first, at most 30: time, foreground/background, memory.
    private(set) var solves: [String] = []
    /// What each client answered per successful extraction, newest first, at most 60:
    /// response time, preroll ads, itags, and which client the chosen stream came from.
    private(set) var clientLog: [String] = []
    /// One line per link when its song ends, fails or is stopped, newest first, at most 40:
    /// client, expiry, how much played, download speed, errors, fallback.
    private(set) var links: [String] = []
    /// The same links as numbers, for the per-client summary.
    private(set) var linkRecords: [LinkRecord] = []
    /// Queue events, newest first, at most 200: gaps between songs, skips, retries.
    private(set) var queueEvents: [String] = []
    /// Songs YouTube called not available, newest first, at most 30, with where they came from.
    private(set) var unavailable: [String] = []
    /// Extractions that reached YouTube, and how many of them were "not available".
    private(set) var resolveCount = 0
    private(set) var unavailableCount = 0
    /// Set at launch if the last session stopped while playing in the background.
    var previousSessionEndedWhilePlaying: Date?
    /// Last state change of that session while it played in the background (song start, buffering, …).
    var previousSessionLastSeen: Date?
    /// Result of the manual stream probe on the debug screen.
    var probeResult: String?
    var audioSessionError: String?

    func recordLaunch() {
        guard launchMs == nil, let start = Self.processStartDate() else { return }
        launchMs = Date().timeIntervalSince(start) * 1000
        launchWasPrewarmed = ProcessInfo.processInfo.environment["ActivePrewarm"] == "1"
    }

    func recordTapToSound(
        videoID: String,
        tap: ContinuousClock.Instant,
        resolved: ContinuousClock.Instant,
        sound: ContinuousClock.Instant,
        extract: ExtractTiming?,
        buffer: BufferSummary?,
        attempts: Int = 1,
        isSaved: Bool = false
    ) {
        let entry = TapToSound(
            videoID: videoID,
            resolveMs: (resolved - tap).milliseconds,
            bufferMs: (sound - resolved).milliseconds,
            extract: extract,
            buffer: buffer,
            attempts: attempts,
            isSaved: isSaved
        )
        tapToSound.insert(entry, at: 0)
        if tapToSound.count > 20 { tapToSound.removeLast() }
    }

    /// Median tap-to-sound per way of getting the link, to compare the direct way with YouTubeKit.
    var tapToSoundMedians: [String] {
        let groups = Dictionary(grouping: tapToSound) { entry in
            if entry.isSaved { return "saved on the phone" }
            if entry.wasPrepared { return "link already there" }
            return entry.extract?.chosenSource == DirectLinkSource.sourceName ? "new direct link" : "new YouTubeKit link"
        }
        return groups.sorted { $0.key < $1.key }.map { name, entries in
            func median(_ value: (TapToSound) -> Double) -> Double {
                let sorted = entries.map(value).sorted()
                return sorted[sorted.count / 2]
            }
            return String(format: "Median, %@ (%ld): %.0f ms = link %.0f + buffer %.0f", name, entries.count,
                          median(\.totalMs), median(\.resolveMs), median(\.bufferMs))
        }
    }

    func recordEnd(videoID: String, itemSeconds: Double, avDuration: Double, realDuration: Double?, realSource: String?, wallSeconds: Double?) {
        var line = String(format: "Ended %@: at %.1f s; AVPlayer duration %.1f s", videoID, itemSeconds, avDuration)
        if let realDuration {
            line += String(format: "; end time %.1f s (%@)", realDuration, realSource ?? "?")
        } else {
            line += "; no end time set"
        }
        if let wallSeconds { line += String(format: "; %.1f s of real time since sound", wallSeconds) }
        Self.push(line, to: &endings, limit: 20)
    }

    func recordSolve(videoID: String, ms: Double, background: Bool, timing: ExtractTiming?, note: String?) {
        var line = String(format: "%@ %@: %.0f ms", background ? "BG" : "FG", videoID, ms)
        if let timing {
            func mb(_ r: MemoryProbe.Reading?) -> String { r.map { String(format: "%.0f", $0.currentMB) } ?? "?" }
            line += ", mem \(mb(timing.beforeFetch)) -> \(mb(timing.afterFetch)) MB"
            if let peak = timing.afterFetch?.peakMB { line += String(format: " (peak %.0f)", peak) }
        }
        if let note { line += ", \(note)" }
        Self.push(line, to: &solves, limit: 30)
        if let timing {
            var entry = String(format: "%@ %@: %@ · slept %.0f ms after fetch (fetch %.0f ms)",
                               background ? "BG" : "FG", videoID, Self.chosenLine(timing), timing.waitMs, timing.fetchMs)
            entry += timing.clients.map { "\n    " + $0 }.joined()
            Self.push(entry, to: &clientLog, limit: 60)
        }
    }

    /// "itag 140 from tvSamsung · ad wait 5.0 s"
    static func chosenLine(_ timing: ExtractTiming) -> String {
        var line = "itag \(timing.chosenItag.map(String.init) ?? "?") from \(timing.chosenSource ?? "?")"
        if let wait = timing.chosenAdWait { line += String(format: " · ad wait %.1f s", wait) }
        return line
    }

    func recordResolveOutcome(unavailable: Bool) {
        resolveCount += 1
        if unavailable { unavailableCount += 1 }
    }

    func recordUnavailable(_ song: String, reason: String, reports: [String]) {
        recordResolveOutcome(unavailable: true)
        Self.push("\(song): \(reason) [\(reports.joined(separator: "; "))]", to: &unavailable, limit: 30)
    }

    struct LinkRecord {
        let source: String
        let failed: Bool
        let fellBack: Bool
        let bytesPerSecond: Double?
    }

    func recordLink(videoID: String, source: String?, url: URL, expiresAt: Date?, linkLife: TimeInterval?,
                    played: Double?, length: Double?, transfer: LinkTransfer, outcome: String,
                    failed: Bool, fellBackTo: String?, error: String?) {
        let client = source ?? "?"
        var parts = ["\(videoID) · \(client)"]
        if let expiresAt {
            var expiry = "expires \(expiresAt.formatted(date: .omitted, time: .shortened))"
            if let linkLife { expiry += " (link life \(Int((linkLife / 60).rounded())) min)" }
            parts.append(expiry)
        } else {
            parts.append("no expiry in link")
        }
        if let played, played.isFinite {
            parts.append(length.map { String(format: "played %.0f/%.0f s", played, $0) } ?? String(format: "played %.0f s", played))
        }
        if let speed = transfer.bytesPerSecond {
            parts.append(String(format: "%.1f MB · observed %.1f MB/s", Double(transfer.bytes) / 1_048_576, speed / 1_048_576))
        } else {
            parts.append("\(transfer.bytes / 1024) KB, no speed logged")
        }
        parts.append("\(transfer.requests) requests")
        parts.append("link for \(IPFamily(link: url)?.rawValue ?? "?"), player over \(transfer.serverFamily?.rawValue ?? "?")")
        let errors = [transfer.lastError, error].compactMap { $0 }
        parts.append("error " + (errors.isEmpty ? "none" : errors.joined(separator: " / ")))
        parts.append("fallback \(fellBackTo ?? "none")")
        if Self.isDRC(url) { parts.append("DRC audio") }
        parts.append(outcome)
        Self.push(parts.joined(separator: " · "), to: &links, limit: 40)
        linkRecords.insert(LinkRecord(source: client, failed: failed, fellBack: fellBackTo != nil,
                                      bytesPerSecond: transfer.bytesPerSecond), at: 0)
        if linkRecords.count > 40 { linkRecords.removeLast() }
    }

    /// Per client: links, failures, fallbacks taken, median download speed.
    var linkSummary: [String] {
        Dictionary(grouping: linkRecords, by: \.source)
            .sorted { $0.key < $1.key }
            .map { client, records in
                let speeds = records.compactMap(\.bytesPerSecond).sorted()
                let median = speeds.isEmpty ? "–" : String(format: "%.1f MB/s", speeds[speeds.count / 2] / 1_048_576)
                return "\(client): \(records.count) links, \(records.filter(\.failed).count) failed, "
                    + "\(records.filter(\.fellBack).count) fell back, median \(median)"
            }
    }

    /// Dynamic-range-compressed audio is marked in the link's `xtags` (e.g. "drc=1").
    private static func isDRC(_ url: URL) -> Bool {
        let xtags = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "xtags" }?.value
        return xtags?.localizedCaseInsensitiveContains("drc") ?? false
    }

    func recordQueueEvent(_ line: String) {
        QueueTest.log(line)
        Self.push(line, to: &queueEvents, limit: 200)
    }

    /// Find bar (0.16.0): on focus on/off and keyboard open/close, page y, bar y, offset and
    /// keyboard height, newest first, at most 40.
    private(set) var findBarLog: [String] = []

    func recordFindBar(_ line: String) {
        Self.push(line, to: &findBarLog, limit: 40)
    }

    /// Lyrics (0.17.0): per song, the query, LRCLIB and YouTube answers and the source used,
    /// newest first, at most 20.
    private(set) var lyricsLog: [String] = []

    func recordLyrics(_ line: String) {
        Self.push(line, to: &lyricsLog, limit: 20)
    }

    /// Why autoplay chose its songs (0.50.0), newest first, at most 60.
    private(set) var autoplayLog: [String] = []

    func recordAutoplay(_ line: String) {
        Self.push(line, to: &autoplayLog, limit: 150)
    }

    /// Radio (autoplay) responses, newest first, at most 10: HTTP status, size, response shape, rows.
    private(set) var radioLog: [String] = []

    func recordRadio(_ line: String) {
        Self.push(line, to: &radioLog, limit: 10)
    }

    private static func push(_ line: String, to list: inout [String], limit: Int) {
        let time = Date().formatted(date: .omitted, time: .standard)
        list.insert("[\(time)] \(line)", at: 0)
        if list.count > limit { list.removeLast() }
    }

    func recordSearch(query: String, timing: SearchTiming, count: Int, detail: String) {
        lastSearch = (query, timing, count)
        lastSearchDetail = detail
    }

    func recordSearchFailure(query: String, message: String, detail: String) {
        lastSearchDetail = "\"\(query)\" failed: \(message) [\(detail)]"
    }

    // MARK: Battery test
    // Reads the level only at start and stop. iOS reports it in 5% steps,
    // so a test needs about an hour to mean anything.

    var batteryTestRunning: Bool { battery != nil && battery?.endedAt == nil }

    func startBatteryTest() {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        battery = BatteryTest(
            startedAt: Date(),
            startLevel: device.batteryLevel,
            unpluggedThroughout: device.batteryState == .unplugged
        )
        device.isBatteryMonitoringEnabled = false
    }

    func stopBatteryTest() {
        guard var test = battery, test.endedAt == nil else { return }
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        test.endedAt = Date()
        test.endLevel = device.batteryLevel
        test.unpluggedThroughout = test.unpluggedThroughout && device.batteryState == .unplugged
        test.peakMemoryMB = MemoryProbe.read()?.peakMB
        device.isBatteryMonitoringEnabled = false
        battery = test
    }

    private static func processStartDate() -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0 else { return nil }
        let start = info.kp_proc.p_un.__p_starttime
        return Date(timeIntervalSince1970: TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000)
    }
}
