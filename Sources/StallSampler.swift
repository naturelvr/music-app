import Darwin
import Foundation

/// Test only: what the main thread does while it doesn't answer. It is held for a moment and the addresses on its stack
/// are read; the names are looked up afterwards.
enum StallSampler {
    static let depth = 160, most = 1500
    nonisolated(unsafe) private static var main: thread_act_t = 0
    nonisolated(unsafe) private static var low: UInt = 0
    nonisolated(unsafe) private static var high: UInt = 0
    nonisolated(unsafe) private static let words = UnsafeMutablePointer<UInt>.allocate(capacity: 34)
    nonisolated(unsafe) private static let frames = UnsafeMutablePointer<UInt>.allocate(capacity: depth * most)
    nonisolated(unsafe) private static let counts = UnsafeMutablePointer<Int>.allocate(capacity: most)

    /// On the main thread.
    static func begin() {
        main = mach_thread_self()
        high = UInt(bitPattern: pthread_get_stackaddr_np(pthread_self()))
        low = high - UInt(pthread_get_stacksize_np(pthread_self()))
        words[0] = 0; frames[0] = 0; counts[0] = 0
    }

    /// Nothing here may ask for memory while the thread is held: it may hold the lock for it.
    static func take(_ index: Int, hold: Bool) {
        var size = mach_msg_type_number_t(68)
        let state = UnsafeMutableRawPointer(words).assumingMemoryBound(to: natural_t.self)
        let row = frames + index * depth
        var n = 0
        if hold { thread_suspend(main) }
        if thread_get_state(main, 6, state, &size) == KERN_SUCCESS {
            let mask: UInt = 0x7FFF_FFFF_FFFF
            row[0] = words[32] & mask; row[1] = words[30] & mask; n = 2
            var fp = words[29] & mask
            while n < depth, fp > low, fp < high - 16, fp & 7 == 0, let p = UnsafePointer<UInt>(bitPattern: fp) {
                let up = p[0] & mask
                row[n] = p[1] & mask; n += 1
                if up <= fp { break }
                fp = up
            }
        }
        if hold { thread_resume(main) }
        counts[index] = n
    }

    /// Only used by the watching thread.
    nonisolated(unsafe) private static var known: [UInt: (image: String, name: String)] = [:]
    private static func name(_ address: UInt) -> (image: String, name: String) {
        if let there = known[address] { return there }
        var info = Dl_info()
        var found = (image: "?", name: "?")
        if let p = UnsafeRawPointer(bitPattern: address), dladdr(p, &info) != 0 {
            if let f = info.dli_fname { found.image = String(cString: f).split(separator: "/").last.map(String.init) ?? "?" }
            if let s = info.dli_sname { found.name = String(cString: s) }
        }
        known[address] = found
        return found
    }

    /// How often each of the app's functions was on the stack, the system's innermost ones, and the test tool's share.
    static func report(_ samples: Int) -> String {
        var app: [String: Int] = [:], system: [String: Int] = [:], leaf: [String: Int] = [:], tool = 0
        for i in 0..<samples {
            var mine = Set<String>(), theirs = Set<String>(), isTool = false
            for k in 0..<counts[i] {
                let (image, symbol) = name(frames[i * depth + k])
                if k == 0 { leaf["\(image):\(symbol.prefix(60))", default: 0] += 1 }
                if image.contains("AXRuntime") || image.contains("ccessibility") || image.contains("XCTAutomation") || image.contains("axbundle") { isTool = true }
                if image.hasPrefix("MusicApp") {
                    if symbol.count < 260, !symbol.contains("QueueTest"), symbol != "main" { mine.insert(symbol) }
                } else { theirs.insert(image) }
            }
            if isTool { tool += 1; continue }
            for s in mine { app[s, default: 0] += 1 }
            for s in theirs { system[s, default: 0] += 1 }
        }
        func top(_ all: [String: Int], _ n: Int) -> String {
            all.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(n).map { "\($0.value) \($0.key)" }.joined(separator: ", ")
        }
        return "looks \(samples), tool \(tool) | app \(top(app, 14)) | system \(top(system, 9)) | inner \(top(leaf, 4))"
    }
}
