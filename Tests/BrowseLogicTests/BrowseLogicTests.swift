import Foundation
import Testing
@testable import BrowseLogic

/// Trimmed real answers (fetched 20 Dec 2026, hl=en; long texts cut, lists cut to 12).
private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

@Suite("Artist page")
struct ArtistPageTests {
    @Test("Header: name, photo (largest), listeners, about")
    func header() throws {
        let page = try BrowseParser.artist(fixture("artist"))
        #expect(page.name == "Arctic Monkeys")
        #expect(page.listeners == "122M")
        #expect(page.photoURL?.contains("=w2560-h1066") == true)
        #expect(page.about?.isEmpty == false)
    }

    @Test("Top songs: 5 rows with plays, artist and album links; the full list's link")
    func topSongs() throws {
        let page = try BrowseParser.artist(fixture("artist"))
        #expect(page.topSongs.map(\.title) == ["I Wanna Be Yours", "Do I Wanna Know?", "505", "No. 1 Party Anthem",
                                               "Why'd You Only Call Me When You're High?"])
        let first = try #require(page.topSongs.first)
        #expect(first.videoID == "nyuo9-OjNNg")
        #expect(first.artist == "Arctic Monkeys")
        #expect(first.artistID == "UC8Yu1_yfN5qPh601Y4btsYw")
        #expect(first.album == "AM")
        #expect(first.albumID == "MPREb_m7saomf2NFN")
        #expect(first.plays == "1.6B plays")
        #expect(first.artworkURL != nil)
        #expect(page.topSongsLink?.browseID == "VLOLAK5uy_kpV5ndrKg5gR5DI4bj1SsqLBGsgBUOC4A")
    }

    @Test("Albums and singles: kinds, years, ids; singles have a discography link, albums none")
    func releases() throws {
        let page = try BrowseParser.artist(fixture("artist"))
        #expect(page.albums.count == 8)
        #expect(page.albums.first?.title == "The Car")
        #expect(page.albums.first?.year == 2022)
        #expect(page.albums.first?.kind == .album)
        #expect(page.albums.first?.id.hasPrefix("MPREb_") == true)
        #expect(page.albumsLink == nil)
        #expect(page.singles.count == 10)
        #expect(page.singles.first?.title == "Opening Night")
        #expect(page.singles.first?.kind == .single)
        #expect(page.singles.first?.year == 2026)
        #expect(page.singlesLink?.browseID == "MPADUC8Yu1_yfN5qPh601Y4btsYw")
        #expect(page.singlesLink?.params != nil)
    }

    @Test("Featured on, playlists by the artist, fans also like; videos left out")
    func carousels() throws {
        let page = try BrowseParser.artist(fixture("artist"))
        #expect(page.featured.first?.title == "Presenting Arctic Monkeys")
        #expect(page.featured.count == 10)
        #expect(page.playlists.first?.title == "Arctic Monkeys Official Videos")
        #expect(page.related.map(\.name).prefix(3) == ["Interpol", "The Smiths", "Red Hot Chili Peppers"])
        #expect(page.related.first?.id == "UCTz1LbApOPI1byhP61ktXdw")
        #expect(page.related.first?.photoURL != nil)
    }

    @Test("Not an artist page: an error naming its shape")
    func wrongPage() throws {
        #expect(throws: BrowseParseError.self) { try BrowseParser.artist(fixture("album")) }
        #expect(throws: BrowseParseError.notJSON) { try BrowseParser.artist(Data("<html>".utf8)) }
    }
}

@Suite("Album page")
struct AlbumPageTests {
    @Test("Header: title, kind, year, artist with link, cover")
    func header() throws {
        let album = try BrowseParser.album(fixture("album"))
        #expect(album.title == "The Car")
        #expect(album.kind == .album)
        #expect(album.year == 2022)
        #expect(album.artist == "Arctic Monkeys")
        #expect(album.artistID == "UC8Yu1_yfN5qPh601Y4btsYw")
        #expect(album.artworkURL != nil)
    }

    @Test("Tracks: 10, durations, plays; artist and cover from the album")
    func tracks() throws {
        let album = try BrowseParser.album(fixture("album"))
        #expect(album.tracks.count == 10)
        let first = try #require(album.tracks.first)
        #expect(first.title == "There'd Better Be A Mirrorball")
        #expect(first.videoID == "FY5CAz6S9kE")
        #expect(first.duration == "4:26")
        #expect(first.plays == "24M plays")
        #expect(first.artist == "Arctic Monkeys")
        #expect(first.album == "The Car")
        #expect(first.artworkURL == album.artworkURL)
    }
}

@Suite("Lists and links")
struct ListTests {
    @Test("Discography grid: singles with years")
    func grid() throws {
        let releases = try BrowseParser.releases(fixture("releases"), defaultKind: .single)
        #expect(releases.count == 12)
        #expect(releases.first?.title == "Opening Night")
        #expect(releases.first?.kind == .single)
        #expect(releases.first?.year == 2026)
    }

    @Test("Full top songs list: rows with durations")
    func topList() throws {
        let tracks = try BrowseParser.listTracks(fixture("topsongs"))
        #expect(tracks.count == 12)
        #expect(tracks.first?.title == "I Wanna Be Yours")
        #expect(tracks.first?.duration == "3:04")
        #expect(tracks.first?.plays == "1.6B plays")
        #expect(tracks.first?.album == "AM")
    }

    @Test("A song's artist and album from the next answer")
    func songLinks() throws {
        let links = try BrowseParser.songLinks(fixture("next"), videoID: "pqrUQrAcfo4")
        #expect(links.artistID == "UC8Yu1_yfN5qPh601Y4btsYw")
        #expect(links.artistName == "Arctic Monkeys")
        #expect(links.albumID == "MPREb_m7saomf2NFN")
        #expect(links.albumTitle == "AM")
    }

    @Test("Search top result: the artist card")
    func topArtist() throws {
        let search = try fixture("search")
        let album = try fixture("album")
        let artist = try #require(BrowseParser.topArtist(search))
        #expect(artist.name == "Arctic Monkeys")
        #expect(artist.id == "UC8Yu1_yfN5qPh601Y4btsYw")
        #expect(BrowseParser.topArtist(album) == nil)
    }
}

@Suite("Small readers")
struct ReaderTests {
    @Test("Listeners, kinds, years, plays, durations")
    func readers() {
        #expect(BrowseParser.listeners("122M monthly audience") == "122M")
        #expect(BrowseParser.listeners("monthly audience") == nil)
        #expect(BrowseParser.kind(["Single", " • ", "2026"], default: .album) == .single)
        #expect(BrowseParser.kind(["EP", " • ", "2014"], default: .album) == .ep)
        #expect(BrowseParser.kind(["2022"], default: .album) == .album)
        #expect(BrowseParser.year(["Album", " • ", "2022"]) == 2022)
        #expect(BrowseParser.year(["Playlist"]) == nil)
        #expect(BrowseParser.isPlays("1.6B plays"))
        #expect(!BrowseParser.isPlays("Arctic Monkeys"))
        #expect(BrowseParser.isDuration("4:26"))
        #expect(BrowseParser.isDuration("1:02:03"))
        #expect(!BrowseParser.isDuration("2022"))
    }
}

@Suite("Artist page rules")
struct ArtistLogicTests {
    private func release(_ id: String, _ kind: ReleaseKind, _ year: Int?) -> BrowseRelease {
        BrowseRelease(id: id, title: id, kind: kind, year: year)
    }

    @Test("Latest release: the newer of the first album and first single; same year: the single")
    func latest() {
        let albums = [release("car", .album, 2022), release("tbhc", .album, 2018)]
        #expect(ArtistLogic.latest(albums: albums, singles: [release("night", .single, 2026)])?.id == "night")
        #expect(ArtistLogic.latest(albums: albums, singles: [release("body", .single, 2022)])?.id == "body")
        #expect(ArtistLogic.latest(albums: albums, singles: [release("old", .single, 2019)])?.id == "car")
        #expect(ArtistLogic.latest(albums: [], singles: [])?.id == nil)
    }

    @Test("Popular releases: latest, then albums newest first, then singles; 4 at most, no repeats")
    func popular() {
        let albums = [release("car", .album, 2022), release("am", .album, 2013), release("tbhc", .album, 2018)]
        let singles = [release("night", .single, 2026), release("body", .single, 2022)]
        #expect(ArtistLogic.popularReleases(albums: albums, singles: singles).map(\.id) == ["night", "car", "tbhc", "am"])
        #expect(ArtistLogic.popularReleases(albums: [release("car", .album, 2022)], singles: singles).map(\.id)
            == ["night", "car", "body"])
        #expect(ArtistLogic.popularReleases(albums: albums, singles: []).map(\.id) == ["car", "tbhc", "am"])
    }

    @Test("Chips: tap selects, tap again clears")
    func chips() {
        #expect(ArtistLogic.toggled(nil, tapped: .albums) == .albums)
        #expect(ArtistLogic.toggled(.albums, tapped: .albums) == nil)
        #expect(ArtistLogic.toggled(.albums, tapped: .singles) == .singles)
    }

    @Test("Credits: whole text or one of the parts; case and accents ignored")
    func credits() {
        #expect(ArtistLogic.credits("Arctic Monkeys", artist: "Arctic Monkeys"))
        #expect(ArtistLogic.credits("Calvin Harris & Dua Lipa", artist: "dua lipa"))
        #expect(ArtistLogic.credits("Beyoncé, JAY-Z", artist: "Beyonce"))
        #expect(ArtistLogic.credits("Drake feat. Rihanna", artist: "Rihanna"))
        #expect(!ArtistLogic.credits("The Arctic Monkeys Tribute", artist: "Arctic Monkeys"))
        #expect(!ArtistLogic.credits("Anything", artist: ""))
    }

    @Test("Durations: seconds and totals")
    func durations() {
        #expect(ArtistLogic.seconds("4:26") == 266)
        #expect(ArtistLogic.seconds("1:02:03") == 3723)
        #expect(ArtistLogic.seconds("x") == nil)
        #expect(ArtistLogic.totalSeconds(["4:26", nil, "0:34"]) == 300)
    }
}
