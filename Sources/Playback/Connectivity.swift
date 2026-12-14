import Foundation
import Network
import os

/// Waits for the network without polling: an NWPathMonitor reports path
/// changes, and the wait ends on the first accepted one.
enum Connectivity {
    static func isOnline() async -> Bool {
        await firstStatus { _ in true } == .satisfied
    }

    static func waitUntilOnline() async {
        _ = await firstStatus { $0 == .satisfied }
    }

    private typealias Waiter = CheckedContinuation<NWPath.Status, Never>

    /// Owns the monitor and the waiting continuation; the lock makes resuming happen once.
    private final class Wait: @unchecked Sendable {
        let monitor = NWPathMonitor()
        private let waiter = OSAllocatedUnfairLock<Waiter?>(initialState: nil)

        func set(_ continuation: Waiter) {
            waiter.withLock { $0 = continuation }
        }

        func finish(_ status: NWPath.Status) {
            let continuation = waiter.withLock { (stored: inout Waiter?) -> Waiter? in
                let value = stored
                stored = nil
                return value
            }
            guard let continuation else { return }
            monitor.cancel()
            continuation.resume(returning: status)
        }
    }

    private static func firstStatus(where accept: @escaping @Sendable (NWPath.Status) -> Bool) async -> NWPath.Status {
        let wait = Wait()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: Waiter) in
                wait.set(continuation)
                if Task.isCancelled {
                    wait.finish(.unsatisfied)
                    return
                }
                wait.monitor.pathUpdateHandler = { path in
                    if accept(path.status) { wait.finish(path.status) }
                }
                wait.monitor.start(queue: DispatchQueue(label: "connectivity"))
            }
        } onCancel: {
            wait.finish(.unsatisfied)
        }
    }
}
