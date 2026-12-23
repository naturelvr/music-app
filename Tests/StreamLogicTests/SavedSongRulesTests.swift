import Foundation
import Testing
@testable import StreamLogic

struct SavedSongRulesTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func file(_ id: String, _ bytes: Int, days: Double) -> SavedSongRules.File {
        .init(videoID: id, bytes: bytes, lastPlayed: now.addingTimeInterval(-days * 86_400))
    }

    @Test func removesSongsNotPlayedFor60Days() {
        let files = [file("new", 1, days: 0), file("old", 1, days: 61), file("edge", 1, days: 59)]
        #expect(SavedSongRules.toRemove(files, now: now, inUse: []) == ["old"])
    }

    @Test func makesRoomFromTheLongestUnplayed() {
        let files = [file("a", 40, days: 1), file("b", 40, days: 3), file("c", 40, days: 2)]
        #expect(SavedSongRules.toRemove(files, now: now, inUse: [], limit: 120) == [])
        #expect(SavedSongRules.toRemove(files, now: now, inUse: [], limit: 100) == ["b"])
        #expect(SavedSongRules.toRemove(files, now: now, inUse: [], limit: 50) == ["b", "c"])
    }

    @Test func neverRemovesASongInUse() {
        let files = [file("a", 40, days: 90), file("b", 40, days: 3), file("c", 40, days: 2)]
        #expect(SavedSongRules.toRemove(files, now: now, inUse: ["a"], limit: 100) == ["b"])
        #expect(SavedSongRules.toRemove(files, now: now, inUse: ["a", "b", "c"], limit: 0) == [])
    }

    @Test func keepsSongsWhenTheClockWentBack() {
        #expect(SavedSongRules.toRemove([file("a", 1, days: -400)], now: now, inUse: []) == [])
    }

    @Test func waitsUntilEnoughIsLoaded() {
        #expect(!SavedSongRules.isLoadedEnough(position: 30, loadedUntil: 80, length: 240))
        #expect(SavedSongRules.isLoadedEnough(position: 30, loadedUntil: 90, length: 240))
        #expect(!SavedSongRules.isLoadedEnough(position: 200, loadedUntil: 230, length: 240))
        #expect(SavedSongRules.isLoadedEnough(position: 200, loadedUntil: 239.5, length: 240))
        #expect(!SavedSongRules.isLoadedEnough(position: 1, loadedUntil: 15, length: 240, ahead: SavedSongRules.coverLoadedAhead))
        #expect(SavedSongRules.isLoadedEnough(position: 1, loadedUntil: 21, length: 240, ahead: SavedSongRules.coverLoadedAhead))
    }

    @Test func acceptsOnlySafeNames() {
        #expect(SavedSongRules.isValid("Py_-3di1yx0"))
        #expect(!SavedSongRules.isValid(""))
        #expect(!SavedSongRules.isValid("../x"))
        #expect(!SavedSongRules.isValid("a.b"))
        #expect(!SavedSongRules.isValid(String(repeating: "a", count: 65)))
    }

    @Test func readsTheFullSize() {
        #expect(SavedSongRules.fileLength(contentRange: "bytes 0-99/4182935") == 4_182_935)
        #expect(SavedSongRules.fileLength(contentRange: "bytes 0-99/*") == nil)
        #expect(SavedSongRules.fileLength(contentRange: nil) == nil)
    }
}
