import Foundation
import Testing
@testable import PlaylistLogic

@Suite("Weekly backup")
struct WeeklyBackupRulesTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86400) }

    @Test("Due when there is none yet or the last one is a week old")
    func due() {
        #expect(WeeklyBackupRules.isDue(last: nil, failedAt: nil, now: now))
        #expect(!WeeklyBackupRules.isDue(last: ago(6.9), failedAt: nil, now: now))
        #expect(WeeklyBackupRules.isDue(last: ago(7), failedAt: nil, now: now))
        #expect(WeeklyBackupRules.isDue(last: ago(40), failedAt: nil, now: now))
        // The clock was wrong once.
        #expect(WeeklyBackupRules.isDue(last: ago(-300), failedAt: nil, now: now))
    }

    @Test("After a failure, again an hour later")
    func failed() {
        #expect(!WeeklyBackupRules.isDue(last: nil, failedAt: now.addingTimeInterval(-600), now: now))
        #expect(WeeklyBackupRules.isDue(last: nil, failedAt: now.addingTimeInterval(-3600), now: now))
    }

    @Test("The newest four stay; exported and renamed files are never touched")
    func cleanUp() {
        let weekly = ["2026-12-30", "2026-12-23", "2027-01-20", "2027-01-06", "2027-01-13", "2026-12-16"]
            .map(WeeklyBackupRules.fileName(day:))
        let others = ["Music backup 2026-12-01.json", "Vela weekly backup 2026-01-01 keep.json", "Vela weekly backup .json",
                      "Vela weekly backup 2026-1-01.json", "Vela weekly backup abcd-ef-gh.json", "notes.txt"]
        #expect(WeeklyBackupRules.toRemove(weekly + others)
            == ["Vela weekly backup 2026-12-23.json", "Vela weekly backup 2026-12-16.json"])
        #expect(WeeklyBackupRules.toRemove(Array(weekly.prefix(4)) + others).isEmpty)
    }

    @Test("A folder in Recently Deleted is gone")
    func deleted() {
        #expect(WeeklyBackupRules.isDeleted(path: "/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/.Trash/Vela/"))
        #expect(!WeeklyBackupRules.isDeleted(path: "/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/Vela/"))
    }
}
