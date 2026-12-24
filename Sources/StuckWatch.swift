import Foundation

/// Test only: does async work still go on, and the main thread? On a thread of its own. The workflow looks at all
/// threads when it says "STUCK".
enum StuckWatch {
    static func start() {
        let thread = Thread {
            while true {
                let shared = DispatchSemaphore(value: 0), main = DispatchSemaphore(value: 0)
                Task.detached { shared.signal() }
                DispatchQueue.main.async { main.signal() }
                if shared.wait(timeout: .now() + 6) == .timedOut { QueueTest.log("STUCK: no async work for 6 s") }
                if main.wait(timeout: .now() + 6) == .timedOut { QueueTest.log("STUCK: the main thread for 6 s") }
                Thread.sleep(forTimeInterval: 1)
            }
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }
}
