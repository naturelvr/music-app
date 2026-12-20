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

@Suite("Find bar pull to reveal")
struct FindBarRevealTests {
    private let liked = 56.0
    private let playlist = 134.0

    @Test("At rest (offset 0) and scrolled into the list: hidden, no touches")
    func hidden() {
        for reveal in [liked, playlist] {
            for offset in [0.0, 10, 300, 2000] {
                let bar = ScrollCollapse.bar(reveal: reveal, offset: offset)
                #expect(bar == ScrollCollapse.Bar(y: 115, progress: 1, scaleY: 0, opacity: 0, hitTesting: false))
            }
        }
    }

    @Test("Playlist: starts at a pull of 20.1, half at 56.95, full at 93.8 and beyond")
    func playlistPull() {
        #expect(ScrollCollapse.bar(reveal: playlist, offset: -20.1).progress == 1)
        let half = ScrollCollapse.bar(reveal: playlist, offset: -56.95)
        #expect(close(half.progress, 0.5))
        #expect(close(half.scaleY, 0.5))
        #expect(half.hitTesting)
        #expect(!ScrollCollapse.bar(reveal: playlist, offset: -50).hitTesting)
        let full = ScrollCollapse.bar(reveal: playlist, offset: -93.8)
        #expect(close(full.progress, 0))
        #expect(ScrollCollapse.bar(reveal: playlist, offset: -134) ==
            ScrollCollapse.Bar(y: 115, progress: 0, scaleY: 1, opacity: 1, hitTesting: true))
        #expect(ScrollCollapse.bar(reveal: playlist, offset: -250).progress == 0)
    }

    @Test("Liked: fully visible when revealed (-56), hidden at rest")
    func likedPull() {
        #expect(ScrollCollapse.bar(reveal: liked, offset: -56).progress == 0)
        #expect(close(ScrollCollapse.bar(reveal: liked, offset: -23.8).progress, 0.5))
        #expect(ScrollCollapse.bar(reveal: liked, offset: 0).progress == 1)
    }

    @Test("The bar never moves: always at 115")
    func fixedTop() {
        for offset in stride(from: -200.0, through: 600, by: 7) {
            #expect(ScrollCollapse.bar(reveal: playlist, offset: offset).y == 115)
        }
    }

    @Test("Pulling back is the exact reverse of pulling")
    func reverse() {
        for reveal in [liked, playlist] {
            let offsets = stride(from: -200.0, through: 200, by: 0.5).map { $0 }
            let down = offsets.map { ScrollCollapse.bar(reveal: reveal, offset: $0) }
            let up = offsets.reversed().map { ScrollCollapse.bar(reveal: reveal, offset: $0) }
            #expect(down == Array(up.reversed()))
        }
    }

    @Test("Pinned (focused or query): fully visible anywhere")
    func pinned() {
        for offset in [-134.0, 0, 500] {
            let bar = ScrollCollapse.bar(reveal: playlist, offset: offset, pinned: 1)
            #expect(bar == ScrollCollapse.Bar(y: 115, progress: 0, scaleY: 1, opacity: 1, hitTesting: true))
        }
    }

    @Test("Unpin fade: the blend scales the hide progress")
    func blend() {
        #expect(close(ScrollCollapse.bar(reveal: playlist, offset: 300, pinned: 0.5).progress, 0.5))
        #expect(ScrollCollapse.bar(reveal: playlist, offset: 300, pinned: 0).progress == 1)
    }

    @Test("Pages: playlist 134, Liked 56, empty playlist has no bar")
    func pages() {
        #expect(ScrollCollapse.Page.playlistWithSongs.revealDistance == 134)
        #expect(ScrollCollapse.Page.likedSongs.revealDistance == 56)
        #expect(ScrollCollapse.Page.emptyPlaylist.revealDistance == nil)
        #expect(ScrollCollapse.bar(page: .emptyPlaylist, offset: -100) == nil)
        #expect(ScrollCollapse.bar(page: .likedSongs, offset: -56)?.progress == 0)
    }
}

@Suite("Find bar settle")
struct FindBarSettleTests {
    private let r = 134.0

    @Test("Pull from the top: past half reveals, less springs back")
    func fromTop() {
        #expect(ScrollCollapse.settleTarget(proposed: -67, gestureStart: 0, reveal: r) == -134)
        #expect(ScrollCollapse.settleTarget(proposed: -100, gestureStart: 0, reveal: r) == -134)
        #expect(ScrollCollapse.settleTarget(proposed: -66.9, gestureStart: 0, reveal: r) == 0)
        #expect(ScrollCollapse.settleTarget(proposed: -5, gestureStart: 0.5, reveal: r) == 0)
    }

    @Test("Rubber band past the zone: revealed")
    func pastZone() {
        #expect(ScrollCollapse.settleTarget(proposed: -134, gestureStart: 0, reveal: r) == -134)
        #expect(ScrollCollapse.settleTarget(proposed: -300, gestureStart: 0, reveal: r) == -134)
    }

    @Test("From the revealed state: push back under half hides, otherwise stays")
    func fromRevealed() {
        #expect(ScrollCollapse.settleTarget(proposed: -30, gestureStart: -134, reveal: r) == 0)
        #expect(ScrollCollapse.settleTarget(proposed: -120, gestureStart: -134, reveal: r) == -134)
    }

    @Test("A fling from the list stops at the top and never reveals")
    func flingFromList() {
        #expect(ScrollCollapse.settleTarget(proposed: -134, gestureStart: 400, reveal: r) == 0)
        #expect(ScrollCollapse.settleTarget(proposed: -80, gestureStart: 2, reveal: r) == 0)
    }

    @Test("Ending in the list or at the top is left alone")
    func untouched() {
        #expect(ScrollCollapse.settleTarget(proposed: 0, gestureStart: -134, reveal: r) == 0)
        #expect(ScrollCollapse.settleTarget(proposed: 250, gestureStart: 0, reveal: r) == 250)
        #expect(ScrollCollapse.settleTarget(proposed: -50, gestureStart: 0, reveal: 0) == -50)
    }

    @Test("Content height: zone + screen; while pinned at least the pin's offset too")
    func minimumHeight() {
        #expect(ScrollCollapse.minimumContentHeight(reveal: 134, screenHeight: 874, offsetAtPin: nil) == 1008)
        #expect(ScrollCollapse.minimumContentHeight(reveal: 134, screenHeight: 874, offsetAtPin: 300) == 1308)
        #expect(ScrollCollapse.minimumContentHeight(reveal: 134, screenHeight: 874, offsetAtPin: -134) == 1008)
        #expect(ScrollCollapse.minimumContentHeight(reveal: 0, screenHeight: 874, offsetAtPin: 50) == 924)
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
            == [.share, .addToPlaylist, .exclude, .removeFromPlaylist, .addToQueue, .goToQueue, .goToAlbum, .goToArtist,
                .goToRadio])
        #expect(SongMenuLogic.items(onMyPlaylist: false)
            == [.share, .addToPlaylist, .exclude, .addToQueue, .goToQueue, .goToAlbum, .goToArtist, .goToRadio])
    }

    @Test("Card: 481.6 high at 386 with seven items; the bottom stays at 867.6 with six")
    func card() {
        #expect(close(SongMenuLogic.height(itemCount: 7), 481.6))
        #expect(close(SongMenuLogic.top(itemCount: 7), 386))
        #expect(close(SongMenuLogic.height(itemCount: 6), 427.9))
        #expect(close(SongMenuLogic.top(itemCount: 6) + SongMenuLogic.height(itemCount: 6), 867.6))
        // 0.18.0: nine items (Go to album / artist), bottom still at 867.6.
        #expect(close(SongMenuLogic.height(itemCount: 9), 589, 1e-6))
        #expect(close(SongMenuLogic.top(itemCount: 9) + SongMenuLogic.height(itemCount: 9), 867.6))
    }

    @Test("Inert items are marked")
    func built() {
        #expect(SongMenuItem.allCases.filter(\.isBuilt)
            == [.addToPlaylist, .removeFromPlaylist, .addToQueue, .goToQueue, .goToAlbum, .goToArtist, .addToLiked])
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
