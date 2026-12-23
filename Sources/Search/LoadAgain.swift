import Foundation

/// Loads that failed because the phone was offline run again by themselves when the internet is back
/// (0.42.0). Retry stays for everything else: a server's error is never repeated from here.
@MainActor
final class LoadAgain {
    static let shared = LoadAgain()

    /// One per key: the newest replaces an older one.
    private var waiting: [String: @MainActor () -> Void] = [:]
    private var task: Task<Void, Never>?
    private var lastRun: Date?

    /// `load` runs once. If it fails offline again, it asks again.
    func whenOnline(_ key: String, _ load: @escaping @MainActor () -> Void) {
        waiting[key] = load
        guard task == nil else { return }
        task = Task {
            await Connectivity.waitUntilOnline()
            // A moment for the new connection; longer while it comes and goes.
            let isAgain = lastRun.map { Date().timeIntervalSince($0) < 60 } ?? false
            try? await Task.sleep(for: isAgain ? .seconds(10) : .seconds(1))
            let loads = Array(waiting.values)
            waiting = [:]
            task = nil
            lastRun = Date()
            for load in loads { load() }
        }
    }
}
