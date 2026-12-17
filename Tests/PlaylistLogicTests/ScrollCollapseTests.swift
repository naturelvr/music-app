import Foundation
import Testing
@testable import PlaylistLogic

private func close(_ a: Double, _ b: Double, _ tolerance: Double = 1e-9) -> Bool {
    abs(a - b) <= tolerance
}

private struct Entry: Equatable {
    let id: String
}
private func entries(_ ids: String...) -> [Entry] { ids.map(Entry.init) }
private func entryKey(_ e: Entry) -> String { e.id }

@Suite("Smoothstep")
struct SmoothstepTests {
    @Test("Edges: 0 -> 0, 1 -> 1, middle 0.5")
    func edges() {
        #expect(ScrollCollapse.smoothstep(0) == 0)
        #expect(ScrollCollapse.smoothstep(1) == 1)
        #expect(close(ScrollCollapse.smoothstep(0.5), 0.5))
        #expect(close(ScrollCollapse.smoothstep(0.25), 0.15625))
    }

    @Test("Out of range is clamped")
    func clamped() {
        #expect(ScrollCollapse.smoothstep(-1) == 0)
        #expect(ScrollCollapse.smoothstep(2) == 1)
    }
}

@Suite("Find bar collapse")
struct FindBarCollapseTests {
    private let liked = 262.0
    private let playlist = 495.4

    @Test("Liked songs: rides with the list before the header line")
    func likedBefore() {
        let rest = ScrollCollapse.bar(restingTop: liked, offset: 0)
        #expect(rest == ScrollCollapse.Bar(y: 262, progress: 0, scaleY: 1, opacity: 1, hitTesting: true))
        let up = ScrollCollapse.bar(restingTop: liked, offset: 100)
        #expect(close(up.y, 162))
        #expect(up.progress == 0)
    }

    @Test("Liked songs: reaches 118 at offset 144, half collapsed at 168, gone at 192")
    func likedAtAndAfter() {
        let at = ScrollCollapse.bar(restingTop: liked, offset: 144)
        #expect(close(at.y, 118))
        #expect(at.progress == 0)

        let half = ScrollCollapse.bar(restingTop: liked, offset: 168)
        #expect(close(half.y, 118))
        #expect(close(half.progress, 0.5))
        #expect(close(half.scaleY, 0.5))
        #expect(close(half.opacity, 0.5))
        #expect(half.hitTesting)

        let past = ScrollCollapse.bar(restingTop: liked, offset: 170)
        #expect(past.progress > 0.5)
        #expect(!past.hitTesting)

        let gone = ScrollCollapse.bar(restingTop: liked, offset: 192)
        #expect(close(gone.y, 118))
        #expect(gone.progress == 1)
        #expect(gone.opacity == 0)
        #expect(gone.scaleY == 0)

        let far = ScrollCollapse.bar(restingTop: liked, offset: 2000)
        #expect(close(far.y, 118))
        #expect(far.progress == 1)
    }

    @Test("Playlist: reaches 118 at offset 377.4, half at 401.4, gone at 425.4")
    func playlistBar() {
        let before = ScrollCollapse.bar(restingTop: playlist, offset: 300)
        #expect(close(before.y, 195.4))
        #expect(before.progress == 0)
        let at = ScrollCollapse.bar(restingTop: playlist, offset: 377.4)
        #expect(close(at.y, 118))
        #expect(close(at.progress, 0))
        let half = ScrollCollapse.bar(restingTop: playlist, offset: 401.4)
        #expect(close(half.progress, 0.5))
        let gone = ScrollCollapse.bar(restingTop: playlist, offset: 425.4)
        #expect(close(gone.progress, 1))
    }

    @Test("Pull-down: the bar moves down with the list, fully visible")
    func pullDown() {
        let bar = ScrollCollapse.bar(restingTop: liked, offset: -50)
        #expect(close(bar.y, 312))
        #expect(bar.progress == 0)
    }

    @Test("Scrolling up is the exact reverse of scrolling down")
    func reverse() {
        for resting in [liked, playlist] {
            let offsets = stride(from: -40.0, through: 600, by: 0.5).map { $0 }
            let down = offsets.map { ScrollCollapse.bar(restingTop: resting, offset: $0) }
            let up = offsets.reversed().map { ScrollCollapse.bar(restingTop: resting, offset: $0) }
            #expect(down == Array(up.reversed()))
        }
    }

    @Test("Pinned (focused or query): never collapses, stays where it is, rises to 118 and stops")
    func pinned() {
        let low = ScrollCollapse.bar(restingTop: liked, offset: 50, pinned: 1)
        #expect(close(low.y, 212))
        #expect(low.progress == 0)

        let high = ScrollCollapse.bar(restingTop: liked, offset: 300, pinned: 1)
        #expect(close(high.y, 118))
        #expect(high.progress == 0)
        #expect(high.opacity == 1)
        #expect(high.scaleY == 1)
        #expect(high.hitTesting)
    }

    @Test("Unpin fade: the blend scales the collapse between pinned and not")
    func blend() {
        let mid = ScrollCollapse.bar(restingTop: liked, offset: 192, pinned: 0.5)
        #expect(close(mid.progress, 0.5))
        let unpinned = ScrollCollapse.bar(restingTop: liked, offset: 192, pinned: 0)
        #expect(unpinned.progress == 1)
    }

    @Test("Pages: Liked 262, playlist 495.4, empty playlist has no bar")
    func pages() {
        #expect(ScrollCollapse.Page.likedSongs.restingBarTop == 262)
        #expect(ScrollCollapse.Page.playlistWithSongs.restingBarTop == 495.4)
        #expect(ScrollCollapse.Page.emptyPlaylist.restingBarTop == nil)
        #expect(ScrollCollapse.bar(page: .emptyPlaylist, offset: 100) == nil)
        #expect(ScrollCollapse.bar(page: .likedSongs, offset: 0)?.y == 262)
    }

    @Test("While pinned the content is at least offset + screen height")
    func minimumHeight() {
        #expect(ScrollCollapse.pinnedMinimumContentHeight(offsetAtPin: 300, screenHeight: 874) == 1174)
        #expect(ScrollCollapse.pinnedMinimumContentHeight(offsetAtPin: -20, screenHeight: 874) == 874)
    }
}

@Suite("Collage on scroll")
struct ScrollCollageTests {
    @Test("Offset 0: in place")
    func zero() {
        #expect(ScrollCollapse.collage(offset: 0) == ScrollCollapse.Collage(translateY: 0, scale: 1, opacity: 1))
    }

    @Test("Offset 40: moves at 35%, starts to zoom, still opaque")
    func forty() {
        let c = ScrollCollapse.collage(offset: 40)
        #expect(close(c.translateY, -14))
        #expect(close(c.scale, 1 + 0.2 * 40 / 387))
        #expect(c.opacity == 1)
    }

    @Test("Offset 200: partly faded")
    func twoHundred() {
        let c = ScrollCollapse.collage(offset: 200)
        #expect(close(c.translateY, -70))
        #expect(close(c.scale, 1 + 0.2 * 200 / 387))
        #expect(close(c.opacity, 1 - 160.0 / 290))
    }

    @Test("Offset 330: fully faded")
    func threeThirty() {
        let c = ScrollCollapse.collage(offset: 330)
        #expect(close(c.translateY, -115.5))
        #expect(c.opacity == 0)
    }

    @Test("Offset 387 and beyond: zoom stops at 1.2")
    func full() {
        let c = ScrollCollapse.collage(offset: 387)
        #expect(close(c.translateY, -135.45))
        #expect(close(c.scale, 1.2))
        #expect(c.opacity == 0)
        #expect(close(ScrollCollapse.collage(offset: 900).scale, 1.2))
    }

    @Test("Pull-down: stretches from the top, no move, opaque")
    func pullDown() {
        let c = ScrollCollapse.collage(offset: -77.4)
        #expect(c.translateY == 0)
        #expect(close(c.scale, 1.2))
        #expect(c.opacity == 1)
    }
}

@Suite("Header fade")
struct HeaderFadeTests {
    @Test("Playlist with songs: 250 -> 300")
    func withSongs() {
        #expect(ScrollCollapse.headerOpacity(page: .playlistWithSongs, offset: 100) == 0)
        #expect(ScrollCollapse.headerOpacity(page: .playlistWithSongs, offset: 250) == 0)
        #expect(close(ScrollCollapse.headerOpacity(page: .playlistWithSongs, offset: 275), 0.5))
        #expect(ScrollCollapse.headerOpacity(page: .playlistWithSongs, offset: 300) == 1)
        #expect(ScrollCollapse.headerOpacity(page: .playlistWithSongs, offset: 900) == 1)
    }

    @Test("Empty playlist: 200 -> 250")
    func empty() {
        #expect(ScrollCollapse.headerOpacity(page: .emptyPlaylist, offset: 200) == 0)
        #expect(close(ScrollCollapse.headerOpacity(page: .emptyPlaylist, offset: 225), 0.5))
        #expect(ScrollCollapse.headerOpacity(page: .emptyPlaylist, offset: 250) == 1)
    }

    @Test("Liked songs: 120 -> 170")
    func liked() {
        #expect(ScrollCollapse.headerOpacity(page: .likedSongs, offset: 120) == 0)
        #expect(close(ScrollCollapse.headerOpacity(page: .likedSongs, offset: 145), 0.5))
        #expect(ScrollCollapse.headerOpacity(page: .likedSongs, offset: 170) == 1)
        #expect(ScrollCollapse.headerOpacity(page: .likedSongs, offset: -30) == 0)
    }
}

@Suite("Add sheet")
struct AddSheetTests {
    @Test("Field: 729 at rest, 714 in Find, 15 above an open keyboard")
    func field() {
        #expect(AddSheetLayout.fieldTop(findMode: false, keyboardHeight: 0) == 729)
        #expect(AddSheetLayout.fieldTop(findMode: true, keyboardHeight: 0) == 714)
        // Keyboard 301: its top is 511 in the sheet (AddFind board) -> 448.
        #expect(AddSheetLayout.fieldTop(findMode: true, keyboardHeight: 301) == 448)
        #expect(AddSheetLayout.fieldTop(findMode: false, keyboardHeight: 301) == 448)
        // A keyboard lower than the field never pushes it down.
        #expect(AddSheetLayout.fieldTop(findMode: true, keyboardHeight: 10) == 714)
    }

    @Test("Tabs: Albums has no content yet; Find chips: only Songs works")
    func tabs() {
        #expect(AddSheetTab.allCases.filter(\.hasContent) == [.songs, .liked, .recent])
        #expect(FindFilter.allCases.count == 5)
        #expect(FindFilter.allCases.filter(\.isAvailable) == [.songs])
    }

    @Test("Adding from the sheet: at the top once, then the check (no second copy)")
    func addFromSheet() {
        var list = entries("a", "b")
        #expect(!PlaylistEditing.contains("c", in: list, key: entryKey))
        let first = PlaylistEditing.adding(Entry(id: "c"), to: list, key: entryKey)
        #expect(first.added)
        list = first.list
        #expect(list == entries("c", "a", "b"))
        #expect(PlaylistEditing.contains("c", in: list, key: entryKey))
        let again = PlaylistEditing.adding(Entry(id: "c"), to: list, key: entryKey)
        #expect(!again.added)
        #expect(again.list == list)
    }

    @Test("Adding from the Songs tab: the row leaves and the reserve refills it")
    func reserveRefill() {
        var rec = RecommendationList(pool: (0..<10).map { Entry(id: "r\($0)") }, key: entryKey)
        #expect(rec.shown.map(\.id) == ["r0", "r1", "r2", "r3", "r4", "r5"])
        let tookR5 = rec.take("r5")
        #expect(tookR5)
        #expect(rec.shown.map(\.id) == ["r0", "r1", "r2", "r3", "r4", "r6"])
        let tookR0 = rec.take("r0")
        #expect(tookR0)
        #expect(rec.shown.map(\.id) == ["r1", "r2", "r3", "r4", "r6", "r7"])
        #expect(rec.reserve.map(\.id) == ["r8", "r9"])
    }
}

@Suite("Song menu and picker")
struct SongMenuPickerTests {
    @Test("Remove from this playlist only on my playlists, in the board's order")
    func items() {
        #expect(SongMenuLogic.items(onMyPlaylist: true)
            == [.share, .addToPlaylist, .exclude, .removeFromPlaylist, .addToQueue, .goToQueue, .goToRadio])
        #expect(SongMenuLogic.items(onMyPlaylist: false)
            == [.share, .addToPlaylist, .exclude, .addToQueue, .goToQueue, .goToRadio])
    }

    @Test("Card: 481.6 high at 386 with seven items; the bottom stays at 867.6 with six")
    func card() {
        #expect(close(SongMenuLogic.height(itemCount: 7), 481.6))
        #expect(close(SongMenuLogic.top(itemCount: 7), 386))
        #expect(close(SongMenuLogic.height(itemCount: 6), 427.9))
        #expect(close(SongMenuLogic.top(itemCount: 6) + SongMenuLogic.height(itemCount: 6), 867.6))
    }

    @Test("Inert items are marked")
    func built() {
        #expect(SongMenuItem.allCases.filter(\.isBuilt) == [.addToPlaylist, .removeFromPlaylist, .addToQueue, .goToQueue])
    }

    @Test("Remove from the playlist, then add again: back at the top")
    func removeThenAdd() {
        let removed = PlaylistEditing.removing("b", from: entries("a", "b", "c"), key: entryKey)
        #expect(removed.removed)
        #expect(removed.list == entries("a", "c"))
        let back = PlaylistEditing.adding(Entry(id: "b"), to: removed.list, key: entryKey)
        #expect(back.list == entries("b", "a", "c"))
    }

    @Test("Picker adds several songs at the top in order, skipping duplicates")
    func addingAll() {
        let r = PlaylistEditing.addingAll(entries("x", "a", "y", "x"), to: entries("a", "b"), key: entryKey)
        #expect(r.added == 2)
        #expect(r.list == entries("x", "y", "a", "b"))
        let none = PlaylistEditing.addingAll(entries("a"), to: entries("a"), key: entryKey)
        #expect(none.added == 0)
        #expect(none.list == entries("a"))
    }

    @Test("Checked only when every picked song is in the playlist")
    func checked() {
        #expect(PickerLogic.isChecked(songIDs: ["a"], in: ["a", "b"]))
        #expect(!PickerLogic.isChecked(songIDs: ["a", "c"], in: ["a", "b"]))
        #expect(!PickerLogic.isChecked(songIDs: [], in: ["a"]))
    }

    @Test("Order: saved-in playlists first, then Liked Songs, then the rest")
    func order() {
        let rows = PickerLogic.order(checked: [false, true, false], likedChecked: false)
        #expect(rows == [.playlist(1), .liked, .playlist(0), .playlist(2)])
        let liked = PickerLogic.order(checked: [false], likedChecked: true)
        #expect(liked == [.liked, .playlist(0)])
    }
}
