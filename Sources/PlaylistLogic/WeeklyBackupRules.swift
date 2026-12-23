import Foundation

/// The weekly backup (0.44.0): when it runs and which old files go. Pure; tested on Ubuntu.
enum WeeklyBackupRules {
    static let every: TimeInterval = 7 * 24 * 60 * 60
    static let kept = 4
    /// After a backup that didn't work: not again before this.
    static let retryAfter: TimeInterval = 60 * 60

    private static let start = "Vela weekly backup "
    private static let end = ".json"

    /// `day` as "2026-12-23".
    static func fileName(day: String) -> String { start + day + end }

    static func isDue(last: Date?, failedAt: Date?, now: Date) -> Bool {
        if let failedAt, abs(now.timeIntervalSince(failedAt)) < retryAfter { return false }
        guard let last else { return true }
        // A date far ahead means that the phone's clock was wrong then.
        return now.timeIntervalSince(last) >= every || last.timeIntervalSince(now) > every
    }

    /// The oldest of the weekly files, until `kept` are left. Exported backups, renamed files and
    /// everything else in the folder are never on this list.
    static func toRemove(_ names: [String]) -> [String] {
        Array(names.filter(isWeekly).sorted(by: >).dropFirst(kept))
    }

    static func isWeekly(_ name: String) -> Bool {
        guard name.hasPrefix(start), name.hasSuffix(end) else { return false }
        let day = name.dropFirst(start.count).dropLast(end.count).split(separator: "-", omittingEmptySubsequences: false)
        return day.map(\.count) == [4, 2, 2] && day.joined().utf8.allSatisfy { (48...57).contains($0) }
    }

    /// A deleted folder is still there for 30 days, and the app could go on writing into it.
    static func isDeleted(path: String) -> Bool {
        path.split(separator: "/").contains(".Trash")
    }
}
