import Foundation
import Testing
@testable import PlaylistLogic

@Suite("Edit playlist")
struct PlaylistEditTests {
    private func session(_ ids: String...) -> PlaylistEditSession { PlaylistEditSession(order: ids) }

    @Test("Minus removes a song; Save lights up")
    func remove() {
        var s = session("a", "b", "c")
        #expect(!s.changed)
        s.remove("b")
        #expect(s.order == ["a", "c"])
        #expect(s.changed)
    }

    @Test("Drag moves a song; moving it back turns Save off")
    func move() {
        var s = session("a", "b", "c", "d")
        s.move("a", to: 2)
        #expect(s.order == ["b", "c", "a", "d"])
        #expect(s.changed)
        s.move("a", to: 0)
        #expect(s.order == ["a", "b", "c", "d"])
        #expect(!s.changed)
        s.move("d", to: 99)
        #expect(s.order == ["a", "b", "c", "d"])
        s.move("zz", to: 0)
        #expect(s.order == ["a", "b", "c", "d"])
    }

    @Test("Select: title, toggling, X clears")
    func select() {
        var s = session("a", "b", "c")
        s.toggle("a")
        #expect(s.selected.isEmpty) // not in Select mode
        #expect(s.title == .edit)
        s.startSelecting()
        #expect(s.title == .selectItems)
        #expect(!s.actionsEnabled)
        s.toggle("a")
        s.toggle("c")
        #expect(s.title == .selected(2))
        s.toggle("a")
        #expect(s.title == .selected(1))
        s.stopSelecting()
        #expect(s.mode == .edit)
        #expect(s.selected.isEmpty)
    }

    @Test("Remove selected")
    func removeSelected() {
        var s = session("a", "b", "c", "d")
        s.startSelecting()
        s.removeSelected()
        #expect(s.order == ["a", "b", "c", "d"])
        s.toggle("b")
        s.toggle("d")
        s.removeSelected()
        #expect(s.order == ["a", "c"])
        #expect(s.selected.isEmpty)
        #expect(s.mode == .select)
    }

    @Test("Move: To top / To bottom keep the selected songs' own order")
    func toTopBottom() {
        var s = session("a", "b", "c", "d", "e")
        s.startSelecting()
        s.showMove()
        #expect(s.mode == .select) // nothing selected yet
        s.toggle("d")
        s.toggle("b")
        s.showMove()
        #expect(s.mode == .move)
        s.moveSelected(toTop: true)
        #expect(s.order == ["b", "d", "a", "c", "e"])
        #expect(s.mode == .select)
        #expect(s.selected == ["b", "d"])
        s.showMove()
        s.moveSelected(toTop: false)
        #expect(s.order == ["a", "c", "e", "b", "d"])
        s.showMove()
        s.backFromMove()
        #expect(s.mode == .select)
    }
}

@Suite("Playlist sort (view only)")
struct PlaylistSortTests {
    private struct Row: Equatable {
        let t: String, a: String, al: String
        let added: Date?
    }
    private func apply(_ sort: PlaylistSort, _ rows: [Row]) -> [String] {
        sort.apply(rows, title: \.t, artist: \.a, album: \.al, added: \.added).map(\.t)
    }
    private let rows = [
        Row(t: "Ultrablue", a: "Lena", al: "Ultrablue", added: Date(timeIntervalSince1970: 30)),
        Row(t: "babylight", a: "Ari", al: "", added: Date(timeIntervalSince1970: 10)),
        Row(t: "Éclair", a: "lena", al: "Atlas", added: nil),
        Row(t: "Track 10", a: "Ari", al: "Atlas", added: Date(timeIntervalSince1970: 20)),
        Row(t: "Track 9", a: "Zed", al: "Bloom", added: Date(timeIntervalSince1970: 40)),
    ]

    @Test("Custom order is the playlist's order")
    func custom() {
        #expect(apply(.custom, rows) == ["Ultrablue", "babylight", "Éclair", "Track 10", "Track 9"])
    }

    @Test("Title: case and accent insensitive, numbers in number order")
    func title() {
        #expect(apply(.title, rows) == ["babylight", "Éclair", "Track 9", "Track 10", "Ultrablue"])
    }

    @Test("Artist and album: ties keep the playlist's order; empty album last")
    func artistAlbum() {
        #expect(apply(.artist, rows) == ["babylight", "Track 10", "Ultrablue", "Éclair", "Track 9"])
        #expect(apply(.album, rows) == ["Éclair", "Track 10", "Track 9", "Ultrablue", "babylight"])
    }

    @Test("Recently added: newest first, undated after")
    func recent() {
        #expect(apply(.recentlyAdded, rows) == ["Track 9", "Ultrablue", "Track 10", "babylight", "Éclair"])
    }

    @Test("YouTube playlists have no Recently added")
    func options() {
        #expect(PlaylistSort.options(hasAddedDates: true).count == 5)
        #expect(PlaylistSort.options(hasAddedDates: false) == [.custom, .title, .artist, .album])
        #expect(PlaylistSort.storageKey("VLPL1") == "playlistSort.VLPL1")
    }
}

@Suite("Name & details")
struct PlaylistDetailsTests {
    @Test("Save only with a change and a name")
    func canSave() {
        func can(_ n: String, _ d: String, cover: Bool = false) -> Bool {
            PlaylistDetailsLogic.canSave(name: n, description: d, coverChanged: cover, savedName: "down",
                                         savedDescription: nil)
        }
        #expect(!can("down", ""))
        #expect(!can(" down ", "  "))
        #expect(can("down bad", ""))
        #expect(can("down", "for nights"))
        #expect(can("down", "", cover: true))
        #expect(!can("   ", "x"))
    }

    @Test("Saved text is trimmed; an empty description is none")
    func cleaned() {
        let c = PlaylistDetailsLogic.cleaned(name: "  Rain \n", description: " \n ")
        #expect(c.name == "Rain")
        #expect(c.description == nil)
    }
}

@Suite("Page and song menus")
struct PageMenuTests {
    @Test("My playlist popover: seven working items; an empty playlist has none that need songs")
    func myPlaylist() {
        #expect(PageMenuLogic.myPlaylist(isEmpty: false)
            == [.sort, .addToThisPlaylist, .editPlaylist, .nameAndDetails, .deletePlaylist, .addToQueue,
                .addToOtherPlaylist])
        #expect(PageMenuLogic.myPlaylist(isEmpty: true)
            == [.sort, .addToThisPlaylist, .nameAndDetails, .deletePlaylist])
    }

    @Test("Saved state picks the item")
    func saved() {
        #expect(PageMenuLogic.ytPlaylist(saved: true)
            == [.sort, .share, .saveToLibrary(saved: true), .addToQueue, .addToOtherPlaylist])
        #expect(PageMenuLogic.album(saved: false) == [.share, .saveToLibrary(saved: false), .addToPlaylist,
                                                       .goToArtist])
        #expect(PageMenuLogic.artist(following: true) == [.share, .follow(following: true)])
    }

    @Test("Share links")
    func links() {
        #expect(PageMenuLogic.shareURL(playlistBrowseID: "VLPLabc") == "https://music.youtube.com/playlist?list=PLabc")
        #expect(PageMenuLogic.shareURL(playlistBrowseID: "OLAK5") == "https://music.youtube.com/playlist?list=OLAK5")
        #expect(PageMenuLogic.shareURL(albumBrowseID: "MPREb_x") == "https://music.youtube.com/browse/MPREb_x")
        #expect(PageMenuLogic.shareURL(artistChannelID: "UC1") == "https://music.youtube.com/channel/UC1")
    }

    @Test("Song cards per page")
    func songCards() {
        #expect(SongMenuLogic.items(for: .album)
            == [.share, .addToPlaylist, .addToLiked, .addToQueue, .goToArtist])
        #expect(SongMenuLogic.items(for: .ytPlaylist)
            == [.share, .addToLiked, .addToPlaylist, .addToQueue])
        #expect(SongMenuLogic.items(for: .artistPopular) == [.share, .addToPlaylist, .addToQueue, .goToAlbum])
        #expect(SongMenuLogic.items(for: .myPlaylist) == SongMenuLogic.items(onMyPlaylist: true))
    }
}
