import Foundation
import Testing
@testable import BrowseLogic

@Suite("Moving covers: finding them")
struct MovingCoverSourceTests {
    private func key(_ artist: String, _ album: String?) -> String? { MovingCoverSource.key(artist: artist, album: album) }

    @Test("The same album, written differently", arguments: [
        ("The Weeknd", "After Hours", "The Weeknd", "After Hours"),
        ("Beyoncé", "Lemonade", "Beyonce", "LEMONADE"),
        ("Dua Lipa & DaBaby", "Levitating", "Dua Lipa", "Levitating - Single"),
        ("Artist", "Songs & Stories", "Artist", "Songs and Stories"),
        ("Artist", "Don’t Stop", "Artist", "Don't Stop"),
        ("Artist", "Name (Deluxe)", "Artist", "Name (Deluxe Edition)"),
        ("Artist", "Name", "Artist", "Name (2015 Remaster)"),
        ("Artist", "Name (Remastered 2009)", "Artist", "Name"),
        ("Artist", "Name", "Artist", "Name (Explicit Version)"),
        ("Artist", "Small", "Artist", "Small - EP"),
    ])
    func same(artist: String, album: String, otherArtist: String, otherAlbum: String) {
        #expect(key(artist, album) != nil)
        #expect(key(artist, album) == key(otherArtist, otherAlbum))
    }

    @Test("Another album", arguments: [
        ("Artist", "Name", "Artist", "Name (Deluxe)"),
        ("Artist", "Name", "Someone", "Name"),
        ("Artist", "Name", "Artist", "Name II"),
        ("Artist", "Name", "Artist", "Name (Live)"),
        ("Artist", "1989", "Artist", "1989 (Taylor's Version)"),
    ])
    func different(artist: String, album: String, otherArtist: String, otherAlbum: String) {
        #expect(key(artist, album) != key(otherArtist, otherAlbum))
    }

    @Test("Names in other scripts and without letters")
    func scripts() {
        #expect(key("Артист", "Албум") != nil)
        #expect(key("Артист", "Албум") != key("Артист", "Друг"))
        #expect(key("Artist", nil) == nil)
        #expect(key("Artist", " ") == nil)
        #expect(key("", "Name") == nil)
        #expect(key("Artist", "÷") == nil)
    }

    private typealias Song = MovingCoverSource.Song

    @Test("The same song on another album")
    func songs() {
        let single = Song(title: "Blinding Lights", artist: "The Weeknd", album: "Blinding Lights")
        #expect(single.songKey == Song(title: "Blinding Lights", artist: "The Weeknd", album: "After Hours").songKey)
        #expect(single.songKey != single.albumKey)
        #expect(single.songKey != Song(title: "Blinding Lights (Remix)", artist: "The Weeknd", album: nil).songKey)
        #expect(Song(title: "Titanium (feat. Sia)", artist: "David Guetta & Sia", album: nil).songKey
            == Song(title: "Titanium", artist: "David Guetta", album: nil).songKey)
        #expect(single.songTerm == "the weeknd Blinding Lights")
    }

    @Test("A live recording isn't looked for by its plain title")
    func live() {
        #expect(Song(title: "Creep", artist: "Radiohead", album: "Live at the Club").songKey == nil)
        #expect(Song(title: "Creep (Live)", artist: "Radiohead", album: "Live at the Club").songKey != nil)
    }

    @Test("Search address")
    func search() throws {
        let url = try #require(MovingCoverSource.searchURL("a One + Two?"))
        #expect(url.absoluteString == "https://music.apple.com/us/search?term=a%20One%20%2B%20Two?")
    }

    private func item(_ title: String, _ kind: String, by artist: String, _ address: String) -> String {
        """
        {"title":"\(title)","subtitle":"Kind\u{202F}·\u{202F}\(artist)","contentDescriptor":{"kind":"\(kind)","url":"\(address)"}}
        """
    }

    private func answer(_ items: [String]) -> String {
        #"<html><script type="application/json" id="serialized-server-data">{"data":[{"data":{"sections":[{"items":["#
            + items.joined(separator: ",") + "]}]}}]}</script></html>"
    }

    @Test("Only albums that match, in Apple's order")
    func albums() throws {
        let base = "https://music.apple.com/us/album/x/"
        let html = answer([
            item("Song", "song", by: "Artist", base + "7?i=70"),
            item("Name (Deluxe)", "album", by: "Artist", base + "1"),
            item("Song (Live)", "song", by: "Artist", base + "8?i=80"),
            item("Name", "album", by: "Artist", base + "2"),
            item("Song", "song", by: "Cover Band", base + "9?i=90"),
            item("Name", "album", by: "Cover Band", base + "3"),
            item("Name (Explicit)", "album", by: "Artist & Guest", base + "4"),
            item("Song (feat. Guest)", "song", by: "Artist & Guest", base + "5?i=50"),
            item("Song", "song", by: "Artist", base + "7?i=71"),
            item("Song", "song", by: "Artist", "https://example.com/album/6?i=60"),
        ])
        let found = try #require(MovingCoverSource.albums(inSearch: html, for: Song(title: "Song", artist: "Artist", album: "Name")))
        #expect(found.named.map(\.id) == [2, 4])
        #expect(found.withSong.map(\.id) == [7, 5])
        #expect(found.withSong.first?.page.absoluteString == base + "7")
        #expect(MovingCoverSource.albums(inSearch: "<html></html>", for: Song(title: "Song", artist: "Artist", album: nil)) == nil)
    }

    private func page(_ artwork: String) -> String {
        """
        <html><script>var a = "</p>";</script><script type="application/json" id="serialized-server-data">
        {"data":[{"data":{"sections":[{"items":[{"title":"Name","subtitleLinks":[{"title":"Artist"}],"videoArtwork":{"dictionary":{"motionDetailSquare":
        {"video":"https://mvod.itunes.apple.com/square.m3u8"}}},"tallVideoArtwork":\(artwork)}]}]}}]}</script></html>
        """
    }

    @Test("The album page: the upright video")
    func albumPage() throws {
        let tall = #"{"dictionary":{"motionDetailTall":{"previewFrame":{"width":2048},"video":"https://mvod.itunes.apple.com/tall.m3u8"}}}"#
        let url = try #require(URL(string: "https://mvod.itunes.apple.com/tall.m3u8"))
        #expect(MovingCoverSource.page(page(tall)) == .video(url, artist: "Artist"))
        #expect(MovingCoverSource.page(page("null")) == .still)
        #expect(MovingCoverSource.page(page(#"{"video":"https://example.com/tall.m3u8"}"#)) == .still)
        #expect(MovingCoverSource.page(page(#"{"video":"http://mvod.itunes.apple.com/tall.m3u8"}"#)) == .still)
        #expect(MovingCoverSource.page("<html></html>") == .unknown)
        #expect(MovingCoverSource.page(#"<script id="serialized-server-data">{"data":"#) == .unknown)
    }

    private func line(_ size: String, _ rate: Int, codec: String = "hvc1.2", range: String = "SDR", _ name: String) -> String {
        "#EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=1,_AVG-BANDWIDTH=1,BANDWIDTH=\(rate),VIDEO-RANGE=\(range),"
            + "CODECS=\"\(codec)\",FRAME-RATE=30.000,RESOLUTION=\(size)\n\(name)\n"
    }

    @Test("The size that is wide enough, with the least data")
    func variant() throws {
        let list = try #require(URL(string: "https://mvod.itunes.apple.com/a/list.m3u8"))
        let all = "#EXTM3U\n" + line("2048x2732", 900, "big.m3u8") + line("1078x1438", 500, "more.m3u8")
            + line("1078x1438", 100, codec: "avc1.64", "old.m3u8") + line("1078x1438", 200, range: "PQ", "hdr.m3u8")
            + line("1078x1438", 300, "right.m3u8") + line("540x720", 50, "small.m3u8")
        #expect(MovingCoverSource.variant(in: all, at: list)?.absoluteString == "https://mvod.itunes.apple.com/a/right.m3u8")
        let small = "#EXTM3U\r\n" + line("270x360", 20, "tiny.m3u8") + line("540x720", 50, "small.m3u8")
        #expect(MovingCoverSource.variant(in: small, at: list)?.lastPathComponent == "small.m3u8")
        #expect(MovingCoverSource.variant(in: "#EXTM3U\n" + line("1078x1438", 100, codec: "avc1.64", "old.m3u8"), at: list) == nil)
        #expect(MovingCoverSource.variant(in: "nothing", at: list) == nil)
    }

    @Test("The one file and its length")
    func file() throws {
        let list = try #require(URL(string: "https://mvod.itunes.apple.com/a/size.m3u8"))
        let pieces = """
            #EXTM3U
            #EXT-X-MAP:URI="cover-.mp4",BYTERANGE="986@0"
            #EXTINF:3.56667,\t
            #EXT-X-BYTERANGE:2229361@986
            cover-.mp4
            #EXTINF:4.86667,\t
            #EXT-X-BYTERANGE:1616848@2230347
            cover-.mp4
            #EXT-X-ENDLIST
            """
        let found = try #require(MovingCoverSource.file(in: pieces, at: list))
        #expect(found.url.absoluteString == "https://mvod.itunes.apple.com/a/cover-.mp4")
        #expect(found.bytes == 3_847_195)
        #expect(found.firstBytes == 2_230_347)
        #expect(found.firstSeconds == 3.56667)
        #expect(MovingCoverSource.file(in: pieces + "\nother.mp4", at: list) == nil)
        #expect(MovingCoverSource.file(in: "#EXTM3U", at: list) == nil)
        #expect(MovingCoverSource.file(in: pieces.replacingOccurrences(of: "\ncover-", with: "\nhttps://example.com/cover-"),
                                       at: list) == nil)
    }
}
