import Foundation
import Testing
@testable import BrowseLogic

/// Videos in Search and pasted links (0.43.0). Trimmed real answers, fetched 23 Dec 2026 (hl=en):
/// searches for "zombie cranberries live" and "taylor swift cruel summer" (both with a video as the
/// top card), and `next` for the video rLCPmF-uxb4.
private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

private func track(_ title: String, _ artist: String, id: String = UUID().uuidString, video: Bool = false) -> BrowseTrack {
    BrowseTrack(videoID: id, title: title, artist: artist, isVideo: video)
}

@Suite("Search: videos")
struct SearchVideoTests {
    @Test("A video's card and the rows inside it: channel, length, cover")
    func card() throws {
        let page = try BrowseParser.search(fixture("search-live"))
        let best = try #require(page.items.first?.track)
        #expect(best.isVideo)
        #expect(best.title == "The Cranberries - Zombie 1999 Live Video")
        #expect(best.artist == "NEA ZIXNH")
        #expect(best.duration == "5:24")
        #expect(best.artworkURL != nil)
        let inside = page.items.dropFirst().prefix(3).compactMap(\.track)
        #expect(inside.map(\.artist) == ["Alt Vault", "irishsoul1981", "The Cranberries"])
        #expect(inside.map(\.videoID) == ["Fa0x3c42pXw", "4xEiaYddUJI", "bG5gqx1953s"])
        #expect(inside.map(\.duration) == ["5:00", "5:21", "5:20"])
        #expect(inside.allSatisfy { $0.isVideo })
    }

    @Test("The best match stays first, every other video goes to the end")
    func order() throws {
        let page = try BrowseParser.search(fixture("search-live"))
        let list = SearchLogic.merge(page, albumTracks: [])
        #expect(list.first?.track?.title == "The Cranberries - Zombie 1999 Live Video")
        let kinds = list.dropFirst().map(\.isVideo)
        let firstVideo = try #require(kinds.firstIndex(of: true))
        #expect(kinds[firstVideo...].allSatisfy { $0 })
        #expect(list.filter(\.isVideo).count == 7)
        #expect(Set(list.map(\.key)).count == list.count)
    }

    @Test("A best match whose song is in the results is hidden, and so are its re-uploads")
    func hidden() throws {
        let page = try BrowseParser.search(fixture("search-video"))
        #expect(page.items.first?.isVideo == true)
        let list = SearchLogic.merge(page, albumTracks: [])
        #expect(list.first?.track?.title == "Cruel Summer")
        #expect(list.first?.isVideo == false)
        let videos = list.filter(\.isVideo).compactMap(\.track)
        #expect(!videos.contains { $0.artist == "Taylor Swift" || $0.artist == "MUSIC FOR YOU" })
        // A cover by somebody else and a live version stay.
        #expect(videos.contains { $0.artist == "First to Eleven" })
        #expect(videos.contains { $0.title == "Taylor Swift Cruel Summer (Live from Eras Tour)" })
    }

    @Test("A video above an album: the album's songs still follow the album")
    func album() {
        let release = BrowseRelease(id: "MPREb_a", title: "Alive 2007", kind: .album)
        let album = SearchItem.album(SearchAlbum(release: release, artist: "Daft Punk", artistID: nil, isExplicit: false))
        let concert = SearchItem.song(track("Daft Punk - Alive 2007 [Full Concert]", "Leo", id: "v", video: true))
        let page = SearchPage(items: [concert, album], dropped: [])
        #expect(SearchLogic.expandsTop(page)?.release.id == "MPREb_a")
        let list = SearchLogic.merge(page, albumTracks: [track("Robot Rock", "Daft Punk", id: "s")])
        #expect(list.map(\.key) == ["song:v", "album:MPREb_a", "song:s"])
    }

    @Test("Only videos: all of them, in YouTube's order")
    func onlyVideos() {
        let items = ["a", "b", "c"].map { SearchItem.song(track("Set \($0)", "Boiler Room", id: $0, video: true)) }
        #expect(SearchLogic.merge(SearchPage(items: items, dropped: []), albumTracks: []) == items)
    }

    @Test("Repeats", arguments: [
        ("Zombie", "The Cranberries"),
        ("The Cranberries - Zombie (Official Music Video)", "TheCranberriesVEVO"),
        ("Cranberries - Zombie [HD]", "somebody"),
        ("Zombie - The Cranberries Lyrics", "somebody"),
        ("The Cranberries: ZOMBIE Official Video", "somebody"),
        ("The Cranberries - Zombie (1994)", "somebody"),
    ])
    func repeats(title: String, channel: String) {
        #expect(VideoRepeat.isRepeat(track(title, channel, video: true), of: [track("Zombie (Remastered 2020)", "The Cranberries")]))
    }

    @Test("Not repeats", arguments: [
        ("Zombie", "Bad Wolves"),
        ("The Cranberries - Zombie (Live)", "The Cranberries"),
        ("The Cranberries - Zombie 1999 Live Video", "NEA ZIXNH"),
        ("The Cranberries - Zombie (Tradução/Legendado)", "Dona Legendas"),
        ("The Cranberries - Linger", "The Cranberries"),
        ("The Cranberries", "The Cranberries"),
        ("???", "The Cranberries"),
    ])
    func others(title: String, channel: String) {
        #expect(!VideoRepeat.isRepeat(track(title, channel, video: true), of: [track("Zombie", "The Cranberries")]))
    }

    @Test("Notes in a song's own name count; guests don't")
    func names() {
        let madonna = [track("Music", "Madonna")]
        #expect(VideoRepeat.isRepeat(track("Madonna - Music (Official Video)", "x", video: true), of: madonna))
        #expect(!VideoRepeat.isRepeat(track("Madonna (Official Video)", "x", video: true), of: madonna))
        let lies = [track("Lies (feat. Lana Del Rey)", "Zach Bryan & Lana Del Rey")]
        #expect(VideoRepeat.isRepeat(track("Zach Bryan - Lies (feat. Lana Del Rey) [Official Audio]", "x", video: true), of: lies))
        // A live song in the results hides nothing.
        #expect(!VideoRepeat.isRepeat(track("Zombie (Live)", "The Cranberries", video: true),
                                      of: [track("Zombie (Live)", "The Cranberries")]))
    }
}

@Suite("Search: pasted links")
struct PastedLinkTests {
    static let cases: [(String, PastedLink)] = [
        ("https://www.youtube.com/watch?v=rLCPmF-uxb4", .video("rLCPmF-uxb4")),
        ("https://music.youtube.com/watch?v=rLCPmF-uxb4&si=abc", .video("rLCPmF-uxb4")),
        ("https://www.youtube.com/watch?list=PL123&v=rLCPmF-uxb4&t=30s", .video("rLCPmF-uxb4")),
        ("https://youtu.be/rLCPmF-uxb4?si=abc", .video("rLCPmF-uxb4")),
        ("youtu.be/rLCPmF-uxb4", .video("rLCPmF-uxb4")),
        ("https://m.youtube.com/shorts/rLCPmF-uxb4", .video("rLCPmF-uxb4")),
        ("https://www.youtube.com/live/rLCPmF-uxb4?feature=share", .video("rLCPmF-uxb4")),
        ("Listen to this https://youtu.be/rLCPmF-uxb4 now", .video("rLCPmF-uxb4")),
        ("https://music.youtube.com/playlist?list=PLMC9KNkIncKtPzgY-5rmhvj7fax8fdxoj",
         .playlist("VLPLMC9KNkIncKtPzgY-5rmhvj7fax8fdxoj")),
        ("https://music.youtube.com/playlist?list=RDCLAK5uy_abc", .playlist("VLRDCLAK5uy_abc")),
        ("https://music.youtube.com/playlist?list=OLAK5uy_nCRu4RJcSGrCwdE3E5va3WBRhA4foubhY",
         .albumList("OLAK5uy_nCRu4RJcSGrCwdE3E5va3WBRhA4foubhY")),
        ("https://music.youtube.com/browse/MPREb_K8qWMWVqXGi", .album("MPREb_K8qWMWVqXGi")),
        ("https://music.youtube.com/browse/VLPL123", .playlist("VLPL123")),
        ("https://music.youtube.com/channel/UCqk3CdGN_j8IR9z4uBbVPSg", .artist("UCqk3CdGN_j8IR9z4uBbVPSg")),
        ("https://www.youtube.com/@LanaDelRey/videos", .name("/@LanaDelRey")),
        ("https://music.youtube.com/watch?list=PL123", .playlist("VLPL123")),
    ]

    @Test("Links", arguments: cases)
    func links(text: String, link: PastedLink) {
        #expect(PastedLink(text) == link)
    }

    @Test("YouTube links with nothing to show", arguments: [
        "https://youtu.be/abc", "https://www.youtube.com/watch", "https://www.youtube.com/playlist?list=WL",
        "https://music.youtube.com/playlist?list=RDAMVMrLCPmF-uxb4", "https://music.youtube.com/library",
        "https://www.youtube.com/watch?v=../../etc/pw", "https://www.youtube.com/@",
    ])
    func other(text: String) {
        #expect(PastedLink(text) == .other)
    }

    @Test("Ordinary searches", arguments: [
        "", "youtube", "youtube.com", "youtube hits 2026", "the weeknd", "https://open.spotify.com/track/abc",
        "https://notyoutube.com/watch?v=rLCPmF-uxb4", "https://youtube.com.evil.example/watch?v=rLCPmF-uxb4",
    ])
    func searches(text: String) {
        #expect(PastedLink(text) == nil)
    }

    @Test("A video by its id: title, channel, length, largest cover")
    func video() throws {
        let video = try #require(try BrowseParser.video(fixture("next-video"), videoID: "rLCPmF-uxb4"))
        #expect(video.title == "Lana Del Rey - Live at Lollapalooza Brasil 2018 (Full HD)")
        #expect(video.artist == "TheBoss")
        #expect(video.duration == "1:37:38")
        #expect(video.isVideo)
        #expect(video.artworkURL?.contains("/sddefault.jpg") == true)
        #expect(video.albumID == nil)
        #expect(try BrowseParser.video(fixture("next-video"), videoID: "aaaaaaaaaaa") == nil)
    }

    @Test("A song by its id: artist and album pages, no video")
    func song() throws {
        let data = try fixture("next")
        let root = try BrowseParser.object(data)
        var items: [BrowseParser.Object] = []
        BrowseParser.collect("playlistPanelVideoRenderer", in: root, into: &items)
        let id = try #require(items.first?["videoId"] as? String)
        let song = try #require(try BrowseParser.video(data, videoID: id))
        #expect(song.title == "Do I Wanna Know?")
        #expect(song.artist == "Arctic Monkeys")
        #expect(song.album == "AM")
        #expect(song.albumID == "MPREb_m7saomf2NFN")
        #expect(song.artistID == "UC8Yu1_yfN5qPh601Y4btsYw")
        #expect(!song.isVideo)
    }

    @Test("A name's page: only artists and channels")
    func name() throws {
        func answer(_ id: String) -> Data { Data(#"{"endpoint":{"browseEndpoint":{"browseId":"\#(id)"}}}"#.utf8) }
        #expect(try BrowseParser.resolvedPage(answer("UCqk3CdGN_j8IR9z4uBbVPSg")) == "UCqk3CdGN_j8IR9z4uBbVPSg")
        #expect(try BrowseParser.resolvedPage(answer("FEmusic_home")) == nil)
    }
}

@Suite("Saved pages: the phone's copy")
struct SavedPageTests {
    @Test("An album and a playlist come back from the file as they were")
    func roundTrip() throws {
        let album = try BrowseParser.album(fixture("album"))
        #expect(!album.tracks.isEmpty)
        #expect(try JSONDecoder().decode(AlbumPage.self, from: JSONEncoder().encode(album)) == album)
        let playlist = try BrowseParser.playlist(fixture("playlist"))
        #expect(try JSONDecoder().decode(PlaylistPage.self, from: JSONEncoder().encode(playlist)) == playlist)
    }
}
