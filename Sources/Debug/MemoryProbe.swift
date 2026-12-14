import Darwin

/// Reads the app's memory footprint as iOS counts it (the number jetsam uses).
/// Not tied to any actor, so extraction code can call it too.
enum MemoryProbe {
    struct Reading: Sendable, Equatable {
        let currentMB: Double
        /// Highest footprint since launch. A rise between two readings
        /// means the new peak happened in between.
        let peakMB: Double
    }

    static func read() -> Reading? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let mb = 1024.0 * 1024.0
        return Reading(
            currentMB: Double(info.phys_footprint) / mb,
            peakMB: Double(info.ledger_phys_footprint_peak) / mb
        )
    }
}
