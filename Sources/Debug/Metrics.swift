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
        var totalMs: Double { resolveMs + bufferMs }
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
    /// How songs ended, newest first, at most 20: where AVPlayer was and how long it played.
    private(set) var endings: [String] = []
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
        buffer: BufferSummary?
    ) {
        let entry = TapToSound(
            videoID: videoID,
            resolveMs: (resolved - tap).milliseconds,
            bufferMs: (sound - resolved).milliseconds,
            extract: extract,
            buffer: buffer
        )
        tapToSound.insert(entry, at: 0)
        if tapToSound.count > 20 { tapToSound.removeLast() }
    }

    func recordEnd(videoID: String, itemSeconds: Double, itemDuration: Double, wallSeconds: Double?) {
        var line = String(format: "Ended %@: at %.1f s of %.1f s", videoID, itemSeconds, itemDuration)
        if let wallSeconds { line += String(format: ", after %.1f s of real time since sound", wallSeconds) }
        endings.insert(line, at: 0)
        if endings.count > 20 { endings.removeLast() }
    }

    func recordSearch(query: String, timing: SearchTiming, count: Int) {
        lastSearch = (query, timing, count)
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
