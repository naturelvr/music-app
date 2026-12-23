import Foundation
import Testing
@testable import BrowseLogic

/// Trimmed real answers (fetched 20 Dec 2026, hl=en, WEB_REMIX): unfiltered searches for
/// "the weeknd" (artist top card) and "ultraviolence" (album top card); the playlist
/// "Lana Del Rey all songs" (147 tracks: first page cut to 12 rows + its continuation, and 5 rows
/// of the next page) and YouTube's own "Presenting The Weeknd".
private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

private func label(_ item: SearchItem) -> String {
    switch item {
    case let .song(track): "\(track.isVideo ? "video" : "song") \(track.title) / \(track.artist)"
    case let .artist(artist): "artist \(artist.name)"
    case let .album(album): "\(album.release.kind.rawValue) \(album.release.title) / \(album.artist)"
    case let .playlist(playlist): "playlist \(playlist.title) / \(playlist.owner)"
    }
}

@Suite("Search: mixed results")
struct SearchParsingTests {
    @Test("Artist top card first, then its 3 songs (artist from the card), then YouTube's order")
    func artistQuery() throws {
        let page = try BrowseParser.search(fixture("search-artist"))
        let labels = page.items.map(label)
        #expect(labels.prefix(6) == [
            "artist The Weeknd",
            "song Coming Down / The Weeknd",
            "song I Was Never There / The Weeknd",
            "song Often / The Weeknd",
            "album Starboy / The Weeknd",
            "album Trilogy / The Weeknd",
        ])
        #expect(labels.contains("single The Idol Episode 3 / The Weeknd & Moses Sumney"))
        #expect(labels.contains("playlist The Weeknd - The Best Of (All The Hits + Best Tracks) / Felipe"))
        #expect(labels.contains("playlist Presenting The Weeknd / YouTube Music"))
        #expect(labels.contains("artist Travis Scott"))
        #expect(page.items.filter { !$0.isVideo }.count == 21)
    }

    @Test("Profiles, episodes and podcasts are dropped and counted; videos are kept")
    func dropped() throws {
        let page = try BrowseParser.search(fixture("search-artist"))
        #expect(page.items.filter(\.isVideo).count == 3)
        #expect(page.dropped.filter { $0 == "Profile" }.count == 3)
        #expect(page.dropped.filter { $0 == "Episode" }.count == 3)
        #expect(page.dropped.filter { $0 == "Podcast" }.count == 3)
        #expect(!page.items.contains { $0.track?.isVideo == false && $0.track?.title.contains("Official") == true })
    }

    @Test("Rows: ids, explicit badge, plays, artist link, photo")
    func rowFields() throws {
        let page = try BrowseParser.search(fixture("search-artist"))
        guard case let .artist(top) = page.items[0] else { Issue.record("top is not an artist"); return }
        #expect(top.id == "UClYV6hHlupm_S_ObS1W-DYw")
        #expect(top.photoURL != nil)
        guard case let .song(cardSong) = page.items[1] else { Issue.record("no card song"); return }
        #expect(cardSong.videoID == "V6NRtknAAWI")
        #expect(cardSong.duration == "4:56")
        #expect(cardSong.artistID == "UClYV6hHlupm_S_ObS1W-DYw")
        let starboy = try #require(page.items.compactMap { item -> SearchAlbum? in
            if case let .album(a) = item, a.release.title == "Starboy" { return a }
            return nil
        }.first)
        #expect(starboy.release.id == "MPREb_FWIMEPTHFsY")
        #expect(starboy.release.kind == .album)
        #expect(starboy.release.year == 2016)
        #expect(starboy.isExplicit)
        #expect(starboy.artistID == "UClYV6hHlupm_S_ObS1W-DYw")
        let hills = try #require(page.items.compactMap { item -> BrowseTrack? in
            if case let .song(t) = item, t.title == "The Hills" { return t }
            return nil
        }.first)
        #expect(hills.videoID == "GfiJowcJiVw")
        #expect(hills.artist == "The Weeknd")
        #expect(hills.isExplicit)
        #expect(hills.plays == "2.9B plays")
        #expect(hills.artworkURL != nil)
        let playlist = try #require(page.items.compactMap { item -> SearchPlaylist? in
            if case let .playlist(p) = item, p.owner == "Felipe" { return p }
            return nil
        }.first)
        #expect(playlist.id == "VLPLYe-Fi7xbhY8bHDdlMcj6DPxVPmBsZ76x")
    }

    @Test("Album top card: the album first, explicit, with its artist link")
    func albumQuery() throws {
        let page = try BrowseParser.search(fixture("search-album"))
        guard case let .album(top) = page.items[0] else { Issue.record("top is not an album"); return }
        #expect(top.release.title == "Ultraviolence")
        #expect(top.release.id.hasPrefix("MPREb_"))
        #expect(top.release.year == 2014)
        #expect(top.artist == "Lana Del Rey")
        #expect(top.artistID == "UCyqq-aiu3vEHuf5NhwmOJcw")
        #expect(top.isExplicit)
        #expect(label(page.items[1]) == "song Ultraviolence / Lana Del Rey")
        #expect(label(page.items[2]) == "artist Lana Del Rey")
        #expect(page.items.contains { label($0) == "single UltraViolence / pETA" })
        #expect(SearchLogic.expandsTop(page)?.release.title == "Ultraviolence")
    }

    @Test("Not a search answer: an error")
    func wrongAnswer() throws {
        #expect(throws: BrowseParseError.self) { try BrowseParser.search(fixture("album")) }
    }
}

@Suite("Search: album songs after the top album")
struct SearchMergeTests {
    private func track(_ id: String, _ title: String, _ artist: String = "Lana Del Rey") -> BrowseTrack {
        BrowseTrack(videoID: id, title: title, artist: artist)
    }

    @Test("The album's songs follow it; the same song further down is taken out")
    func merge() throws {
        let page = try BrowseParser.search(fixture("search-album"))
        let album = [track("a1", "Cruel World"), track("XAY2F3eFhKQ", "Ultraviolence"), track("a3", "Shades Of Cool")]
        let merged = SearchLogic.merge(page, albumTracks: album).map(label)
        #expect(merged.prefix(5) == [
            "album Ultraviolence / Lana Del Rey",
            "song Cruel World / Lana Del Rey",
            "song Ultraviolence / Lana Del Rey",
            "song Shades Of Cool / Lana Del Rey",
            "artist Lana Del Rey",
        ])
        #expect(merged.filter { $0 == "song Ultraviolence / Lana Del Rey" }.count == 1)
    }

    @Test("Same title and artist under another video id: shown once")
    func sameTitle() throws {
        let page = try BrowseParser.search(fixture("search-album"))
        let merged = SearchLogic.merge(page, albumTracks: [])
        #expect(merged.filter { label($0) == "song Ultra Violence / The Oppressed" }.count == 1)
        // Other artists' songs with the same title stay.
        #expect(merged.contains { label($0) == "song Ultraviolence / New Order" })
    }

    @Test("Only albums and EPs expand, not singles or other tops")
    func expands() throws {
        let artistPage = try BrowseParser.search(fixture("search-artist"))
        #expect(SearchLogic.expandsTop(artistPage) == nil)
        let single = SearchAlbum(release: BrowseRelease(id: "MPREb_x", title: "One", kind: .single, year: 2024),
                                 artist: "A", artistID: nil, isExplicit: false)
        #expect(SearchLogic.expandsTop(SearchPage(items: [.album(single)], dropped: [])) == nil)
        var ep = single
        ep.release.kind = .ep
        #expect(SearchLogic.expandsTop(SearchPage(items: [.album(ep)], dropped: [])) != nil)
    }

    @Test("The album's own songs with the same title both stay")
    func albumTwins() throws {
        let page = try BrowseParser.search(fixture("search-album"))
        let album = [track("i1", "Interlude"), track("i2", "Interlude")]
        let merged = SearchLogic.merge(page, albumTracks: album).map(label)
        #expect(merged.filter { $0 == "song Interlude / Lana Del Rey" }.count == 2)
    }

    @Test("Empty answer: empty list")
    func empty() {
        #expect(SearchLogic.merge(SearchPage(items: [], dropped: ["Profile"]), albumTracks: []).isEmpty)
    }
}

@Suite("Playlist page")
struct PlaylistPageTests {
    @Test("Community playlist: title, owner, views, count, cover, rows, continuation")
    func community() throws {
        let page = try BrowseParser.playlist(fixture("playlist"))
        #expect(page.title == "Lana Del Rey all songs")
        #expect(page.owner == "Eleni Aggel")
        #expect(page.views == "23M views")
        #expect(page.trackCount == 147)
        #expect(page.artworkURL != nil)
        #expect(page.tracks.count == 12)
        let first = try #require(page.tracks.first)
        #expect(first.title == "Brooklyn Baby")
        #expect(first.videoID == "W5TuD15dgHI")
        #expect(first.artist == "Lana Del Rey")
        #expect(first.album == "Ultraviolence")
        #expect(first.duration == "5:52")
        #expect(page.continuation?.isEmpty == false)
        #expect(SearchLogic.playlistCount(page) == 147)
    }

    @Test("Next page: rows, and no further continuation at the end")
    func more() throws {
        let (tracks, continuation) = try BrowseParser.playlistMore(fixture("playlist-more"))
        #expect(tracks.count == 5)
        #expect(tracks.first?.title == "Text Book")
        #expect(continuation == nil)
    }

    @Test("YouTube's own playlist: owner YouTube Music, no views, count from 'songs'")
    func youtubeOwn() throws {
        let page = try BrowseParser.playlist(fixture("playlist-youtube"))
        #expect(page.title == "Presenting The Weeknd")
        #expect(page.owner == "YouTube Music")
        #expect(page.views == nil)
        #expect(page.trackCount == 53)
        #expect(page.tracks.count == 12)
        #expect(page.continuation == nil)
    }

    @Test("Track counts")
    func counts() {
        #expect(BrowseParser.trackCount("147 tracks") == 147)
        #expect(BrowseParser.trackCount("1 song") == 1)
        #expect(BrowseParser.trackCount("1,204 songs") == 1204)
        #expect(BrowseParser.trackCount("23M views") == nil)
    }

    @Test("Not a playlist answer: an error")
    func wrong() throws {
        #expect(throws: BrowseParseError.self) { try BrowseParser.playlist(fixture("artist")) }
        #expect(throws: BrowseParseError.self) { try BrowseParser.playlistMore(fixture("album")) }
    }
}
