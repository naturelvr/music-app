import Foundation
import Testing
@testable import BrowseLogic

/// Trimmed real home feed answers (fetched 20 Dec 2026, hl=en, gl=US, signed out; shelves cut to 8 items).
private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

@Suite("Home feed")
struct HomeParsingTests {
    @Test("First answer: 3 shelves, the continuation token and the visitor id")
    func first() throws {
        let page = try BrowseParser.home(fixture("home"))
        #expect(page.shelves.map(\.title) == ["Take it easy", "Song mixes", "All hits"])
        #expect(page.continuation?.isEmpty == false)
        #expect(page.visitorData?.hasPrefix("CgtYRUlFSW") == true)
    }

    @Test("Cover shelf: playlist cards with id, title, subtitle and the largest cover")
    func cards() throws {
        let shelf = try #require(try BrowseParser.home(fixture("home")).shelves.first)
        #expect(!shelf.isSongs)
        #expect(shelf.strapline == nil)
        #expect(shelf.cards.count == 8)
        let card = try #require(shelf.cards.first)
        #expect(card.id == "VLRDCLAK5uy_nDL8KeBrUagwyISwNmyEiSfYgz1gVCesg")
        #expect(card.kind == .playlist)
        #expect(card.title == "Mellow Pop Classics")
        #expect(card.subtitle == "Robbie Williams, Ed Sheeran, Avril Lavigne, Lewis Capaldi")
        #expect(card.artworkURL?.contains("w544") == true)
    }

    @Test("Song shelf: rows with video id, artist and plays split apart")
    func songs() throws {
        let shelf = try BrowseParser.home(fixture("home")).shelves[1]
        #expect(shelf.isSongs)
        #expect(shelf.cards.isEmpty)
        #expect(shelf.songs.count == 8)
        let song = shelf.songs[1]
        #expect(song.videoID == "ZSRzCbpIxZo")
        #expect(song.title == "Snowman")
        #expect(song.artist == "Sia")
        #expect(song.plays == "1.2B plays")
        #expect(song.artworkURL != nil)
    }

    @Test("Strapline above the title")
    func strapline() throws {
        let shelf = try BrowseParser.home(fixture("home")).shelves[2]
        #expect(shelf.title == "All hits")
        #expect(shelf.strapline == "THE BIGGEST HITS OF ALL TIMES!")
    }

    @Test("Further page: shelves, albums mixed with a playlist, a next token")
    func more() throws {
        let page = try BrowseParser.homeMore(fixture("home-more"))
        #expect(page.shelves.map(\.title) == ["The sound of autumn", "Featured playlists for you", "New releases"])
        #expect(page.continuation != nil)
        #expect(page.visitorData == nil)
        let releases = page.shelves[2].cards
        #expect(releases.first?.kind == .playlist)
        #expect(releases[1].kind == .album)
        #expect(releases[1].id == "MPREb_xQBJ8esoHp9")
        #expect(releases[1].subtitle == "Album • Grand Theft Auto VI")
    }

    @Test("Last page: no token")
    func last() throws {
        let page = try BrowseParser.homeMore(fixture("home-last"))
        #expect(page.shelves.map(\.title) == ["Covers and remixes"])
        #expect(page.shelves[0].isSongs)
        #expect(page.continuation == nil)
    }

    @Test("Wrong answers throw")
    func wrong() {
        #expect(throws: BrowseParseError.self) { try BrowseParser.home(Data("{}".utf8)) }
        #expect(throws: BrowseParseError.self) { try BrowseParser.homeMore(Data("{\"contents\":{}}".utf8)) }
        #expect(throws: BrowseParseError.notJSON) { try BrowseParser.home(Data("nope".utf8)) }
    }

    @Test("Plays split only when the tail is a play count")
    func splitPlays() {
        let both = BrowseTrack(videoID: "a", title: "t", artist: "A & B • 568M plays")
        #expect(BrowseParser.splitPlays(both).artist == "A & B")
        #expect(BrowseParser.splitPlays(both).plays == "568M plays")
        let plain = BrowseTrack(videoID: "a", title: "t", artist: "A • B")
        #expect(BrowseParser.splitPlays(plain).artist == "A • B")
        #expect(BrowseParser.splitPlays(plain).plays == nil)
        var unlinked = BrowseTrack(videoID: "a", title: "t", artist: "")
        unlinked.plays = "C • 3M plays"
        #expect(BrowseParser.splitPlays(unlinked).artist == "C")
        #expect(BrowseParser.splitPlays(unlinked).plays == "3M plays")
    }

    @Test("Shelves survive the cache (Codable round trip)")
    func codable() throws {
        let shelves = try BrowseParser.home(fixture("home")).shelves
        let back = try JSONDecoder().decode([HomeShelf].self, from: JSONEncoder().encode(shelves))
        #expect(back == shelves)
    }

    @Test("New releases: the albums only, nil when the shelf isn't there")
    func newReleases() throws {
        let more = try BrowseParser.homeMore(fixture("home-more")).shelves
        let releases = try #require(HomeLayout.newReleases(in: more))
        #expect(releases.first?.id == "MPREb_xQBJ8esoHp9")
        #expect(releases.allSatisfy { $0.kind == .album })
        #expect(HomeLayout.newReleases(in: try BrowseParser.home(fixture("home")).shelves) == nil)
        #expect(HomeLayout.newReleases(in: []) == nil)
    }

    @Test("Release subtitle without its kind")
    func releaseArtist() {
        #expect(HomeLayout.artist(of: "Album • Ariana Grande") == "Ariana Grande")
        #expect(HomeLayout.artist(of: "Single • A • B") == "A • B")
        #expect(HomeLayout.artist(of: "Ariana Grande") == "Ariana Grande")
    }

    @Test("Titles without guests and remaster notes", arguments: [
        ("Let The Light In (feat. Father John Misty)", "Let The Light In"),
        ("Cowboys and Angels (2010 Remastered Version)", "Cowboys and Angels"),
        ("Song [ft. Someone] (Remastered 2011)", "Song"),
        ("Song (Live / Remastered)", "Song (Live / Remastered)"),
        ("Song (feat. A) (Remix)", "Song (Remix)"),
        ("(What's the Story) Morning Glory?", "(What's the Story) Morning Glory?"),
        ("Aircraft (Gift)", "Aircraft (Gift)"),
        ("505", "505"),
        ("(feat. Nobody)", "(feat. Nobody)"),
    ])
    func shortTitle(title: String, short: String) {
        #expect(HomeLayout.shortTitle(title) == short)
    }
}
