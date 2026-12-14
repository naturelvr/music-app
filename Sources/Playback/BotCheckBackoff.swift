import Foundation

/// After YouTube asks to confirm we're not a bot, the app stops extracting for
/// 5 minutes, then 15, then 60 if it happens again without a success in between.
/// One manual retry is allowed during the first back-off. Saved on the phone so
/// a relaunch doesn't get around it.
struct BotCheckBackoff: Codable, Equatable {
    static let steps: [TimeInterval] = [5 * 60, 15 * 60, 60 * 60]
    private static let key = "botCheckBackoff"

    /// 0: no bot check since the last success. 1-3: which step was used last.
    private(set) var level = 0
    private(set) var until: Date?
    private(set) var manualRetryAvailable = false

    func isActive(at now: Date = Date()) -> Bool {
        guard let until else { return false }
        return until > now
    }

    mutating func trigger(at now: Date = Date()) {
        level = min(level + 1, Self.steps.count)
        until = now.addingTimeInterval(Self.steps[level - 1])
        manualRetryAvailable = level == 1
    }

    mutating func useManualRetry() {
        manualRetryAvailable = false
    }

    mutating func succeeded() {
        level = 0
        until = nil
        manualRetryAvailable = false
    }

    static func load() -> BotCheckBackoff {
        guard let data = UserDefaults.standard.data(forKey: key),
              let value = try? JSONDecoder().decode(BotCheckBackoff.self, from: data) else { return BotCheckBackoff() }
        return value
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
