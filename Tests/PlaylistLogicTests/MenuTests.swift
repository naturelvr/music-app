import Testing
@testable import PlaylistLogic

@Suite("Menus (0.25.0)")
struct MenuTests {
    @Test("Song menu: one order everywhere, only what makes no sense on the page is left out")
    func song() {
        let keep: [SongMenuItem] = [.like, .addToPlaylist, .addToQueue, .share]
        #expect(SongMenuLogic.groups(for: .other) == [keep, [.goToAlbum, .goToArtist]])
        #expect(SongMenuLogic.groups(for: .album) == [keep, [.goToArtist]])
        #expect(SongMenuLogic.groups(for: .artist) == [keep, [.goToAlbum]])
        #expect(SongMenuLogic.groups(for: .nowPlaying) == [[.addToPlaylist, .share], [.goToAlbum, .goToArtist]])
    }

    @Test("Remove from this playlist: last, only on my playlists")
    func removeLast() {
        #expect(SongMenuLogic.groups(for: .myPlaylist).last == [.removeFromPlaylist])
        for place in [SongMenuPlace.other, .album, .artist, .nowPlaying] {
            #expect(!SongMenuLogic.groups(for: place).joined().contains(.removeFromPlaylist))
        }
    }

    @Test("My playlist: Delete last; an empty one has no items that need songs")
    func myPlaylist() {
        #expect(PageMenuLogic.myPlaylist(isEmpty: false, onPage: true)
            == [[.sort], [.addToThisPlaylist, .editPlaylist, .nameAndDetails], [.addToOtherPlaylist, .addToQueue],
                [.deletePlaylist]])
        #expect(PageMenuLogic.myPlaylist(isEmpty: true, onPage: true)
            == [[.sort], [.addToThisPlaylist, .nameAndDetails], [.deletePlaylist]])
    }

    @Test("Touch and hold: the page's menu without Sort")
    func held() {
        #expect(PageMenuLogic.myPlaylist(isEmpty: false, onPage: false)
            == Array(PageMenuLogic.myPlaylist(isEmpty: false, onPage: true).dropFirst()))
        #expect(PageMenuLogic.liked(onPage: true) == [[.sort], [.addToOtherPlaylist, .addToQueue]])
        #expect(PageMenuLogic.liked(onPage: false) == [[.addToOtherPlaylist, .addToQueue]])
        #expect(PageMenuLogic.ytPlaylist(saved: true, onPage: false)
            == [[.saveToLibrary(saved: true), .addToOtherPlaylist, .addToQueue, .share]])
    }

    @Test("Albums and artists")
    func albumAndArtist() {
        let keep: [PageMenuItem] = [.saveToLibrary(saved: false), .addToPlaylist, .addToQueue, .share]
        #expect(PageMenuLogic.album(saved: false) == [keep, [.goToArtist]])
        #expect(PageMenuLogic.album(saved: false, onArtistPage: true) == [keep])
        #expect(PageMenuLogic.artist(following: true) == [[.follow(following: true), .share]])
    }

    @Test("A mix has no Share; Go to artist only for an artist's mix")
    func mix() {
        #expect(PageMenuLogic.mix(isArtistMix: false) == [[.addToOtherPlaylist, .addToQueue]])
        #expect(PageMenuLogic.mix(isArtistMix: true) == [[.addToOtherPlaylist, .addToQueue], [.goToArtist]])
    }

    @Test("Share links")
    func links() {
        #expect(ShareLinks.song("abc123") == "https://music.youtube.com/watch?v=abc123")
        #expect(ShareLinks.playlist("VLPLabc") == "https://music.youtube.com/playlist?list=PLabc")
        #expect(ShareLinks.playlist("OLAK5") == "https://music.youtube.com/playlist?list=OLAK5")
        #expect(ShareLinks.album("MPREb_x") == "https://music.youtube.com/browse/MPREb_x")
        #expect(ShareLinks.artist("UC1") == "https://music.youtube.com/channel/UC1")
    }
}
