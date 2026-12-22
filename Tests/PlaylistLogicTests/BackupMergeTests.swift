import Testing
@testable import PlaylistLogic

@Suite("Backup import (0.27.0)")
struct BackupMergeTests {
    private struct Item: Equatable {
        var id: String
        var plays = 1
    }

    @Test("Only missing items are added, after mine and in the backup's order")
    func adds() {
        let result = BackupMerge.merged(["b", "a"], with: ["c", "a", "d"], key: { $0 })
        #expect(result.list == ["b", "a", "c", "d"])
        #expect(result.added == 2)
    }

    @Test("Mine wins when an item is in both")
    func keepsMine() {
        let result = BackupMerge.merged([Item(id: "a", plays: 5)], with: [Item(id: "a", plays: 9)], key: \.id)
        #expect(result.list == [Item(id: "a", plays: 5)])
        #expect(result.added == 0)
    }

    @Test("Importing twice changes nothing the second time")
    func twice() {
        let backup = [Item(id: "a", plays: 9), Item(id: "b", plays: 2)]
        let higher = { (mine: Item, other: Item) in Item(id: mine.id, plays: max(mine.plays, other.plays)) }
        let once = BackupMerge.merged([Item(id: "a", plays: 5)], with: backup, key: \.id, combine: higher)
        let again = BackupMerge.merged(once.list, with: backup, key: \.id, combine: higher)
        #expect(once.list == backup)
        #expect(again.list == once.list)
        #expect(again.added == 0)
    }

    @Test("A repeat inside the backup is added once; an empty phone gets everything")
    func empty() {
        let result = BackupMerge.merged([], with: ["a", "b", "a"], key: { $0 })
        #expect(result.list == ["a", "b"])
        #expect(result.added == 2)
    }

    @Test("Play log: only the lines this phone doesn't have")
    func lines() {
        #expect(BackupMerge.missingLines(in: "1\n2\n", from: "2\n3\n4\n") == ["3", "4"])
        #expect(BackupMerge.missingLines(in: "", from: "1\n1\n") == ["1"])
        #expect(BackupMerge.missingLines(in: "1\n", from: "").isEmpty)
    }
}
