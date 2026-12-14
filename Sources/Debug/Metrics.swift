import Darwin
import Foundation
import Observation

/// Numbers for the hidden debug screen. Nothing here runs in the background:
/// values are recorded when events happen, and memory is read on demand.
@MainActor
@Observable
final class Metrics {
    struct TapToSound: Identifiable {
        let id = UUID()
        let resolveMs: Double
        let bufferMs: Double
        var totalMs: Double { resolveMs + bufferMs }
    }

    struct Memory {
        let currentMB: Double
        let peakMB: Double
    }

    /// Process start to first screen, in ms.
    private(set) var launchMs: Double?
    /// iOS can start the process early ("prewarm"), which inflates launch time.
    private(set) var launchWasPrewarmed = false
    /// Newest first, at most 20.
    private(set) var tapToSound: [TapToSound] = []
    var audioSessionError: String?

    func recordLaunch() {
        guard launchMs == nil, let start = Self.processStartDate() else { return }
        launchMs = Date().timeIntervalSince(start) * 1000
        launchWasPrewarmed = ProcessInfo.processInfo.environment["ActivePrewarm"] == "1"
    }

    func recordTapToSound(tap: ContinuousClock.Instant, resolved: ContinuousClock.Instant, sound: ContinuousClock.Instant) {
        let entry = TapToSound(resolveMs: Self.ms(resolved - tap), bufferMs: Self.ms(sound - resolved))
        tapToSound.insert(entry, at: 0)
        if tapToSound.count > 20 { tapToSound.removeLast() }
    }

    /// The app's memory footprint as iOS counts it (the number jetsam uses).
    static func memory() -> Memory? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let mb = 1024.0 * 1024.0
        return Memory(
            currentMB: Double(info.phys_footprint) / mb,
            peakMB: Double(info.ledger_phys_footprint_peak) / mb
        )
    }

    private static func processStartDate() -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0 else { return nil }
        let start = info.kp_proc.p_un.__p_starttime
        return Date(timeIntervalSince1970: TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000)
    }

    private static func ms(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15
    }
}
