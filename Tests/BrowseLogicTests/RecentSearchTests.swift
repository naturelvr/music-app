import Foundation
import Testing
@testable import BrowseLogic

/// Recent searches with artists, albums and playlists (0.43.0).
struct RecentSearchTests {
    private let date = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("A file from before 0.43.0: every row is a song")
    func oldFile() throws {
        let json = #"""
        [{"videoID":"abc","title":"Zombie","artist":"The Cranberries","album":"No Need to Argue","duration":"5:07",
          "artworkURL":"https://example.com/a.jpg","isExplicit":false,"playedAt":800000000},
         {"videoID":"def","title":"Linger","artist":"The Cranberries","isExplicit":true,"playedAt":799999999}]
        """#
        let rows = try JSONDecoder().decode([RecentSearch].self, from: Data(json.utf8))
        #expect(rows.map(\.kind) == [.song, .song])
        #expect(rows.map(\.id) == ["abc", "def"])
        #expect(rows[0].artworkURL?.absoluteString == "https://example.com/a.jpg")
        #expect(rows[0].playedAt == date)
        #expect(rows[1].isExplicit)
        #expect(rows.allSatisfy { $0.page == nil })
    }

    @Test("Pages come back from the file as they were opened")
    func pages() throws {
        let release = BrowseRelease(id: "MPREb_a", title: "Zombie", kind: .ep, year: nil, artworkURL: "https://example.com/z.jpg")
        let items: [SearchItem] = [
            .artist(BrowseArtist(id: "UCa", name: "The Cranberries", photoURL: "https://example.com/c.jpg")),
            .album(SearchAlbum(release: release, artist: "The Cranberries", artistID: "UCa", isExplicit: true)),
            .playlist(SearchPlaylist(id: "VLa", title: "Best of", owner: "Somebody", artworkURL: nil)),
        ]
        let rows = items.compactMap { RecentSearch(page: $0, openedAt: date) }
        #expect(rows.map(\.kind) == [.artist, .ep, .playlist])
        let back = try JSONDecoder().decode([RecentSearch].self, from: JSONEncoder().encode(rows))
        #expect(back == rows)
        #expect(back.compactMap(\.page) == items)
    }

    @Test("Songs and videos are not pages")
    func songs() {
        #expect(RecentSearch(page: .song(BrowseTrack(videoID: "a", title: "A", artist: "B")), openedAt: date) == nil)
    }

    @Test("The account's are added: each once, newest first, twenty at most")
    func merged() {
        func row(_ id: String, _ title: String, _ minutes: Double) -> RecentSearch {
            RecentSearch(id: id, kind: .song, title: title, artist: "Mara Lind", playedAt: date.addingTimeInterval(minutes * 60))
        }
        let here = [row("a", "One", 5), row("b", "Two", 1)], saved = [row("c", "Three", 3), row("d", "One", 9)]
        #expect(RecentSearch.merged(here, saved, most: 20).map(\.id) == ["a", "c", "b"])
        #expect(RecentSearch.merged(here, saved, most: 2).map(\.id) == ["a", "c"])
        #expect(RecentSearch.merged(here, [], most: 20) == here)
        #expect(RecentSearch.merged([], here, most: 20) == here)
    }

    @Test("Copies of a song share a row; an album with the song's name doesn't")
    func keys() {
        func row(_ id: String, _ kind: RecentSearch.Kind, _ title: String) -> RecentSearch {
            RecentSearch(id: id, kind: kind, title: title, artist: "The Cranberries", playedAt: date)
        }
        let song = row("a", .song, "Zombie")
        #expect(row("b", .song, "Zombie (Remastered 2020)").key == song.key)
        #expect(row("c", .single, "Zombie").key != song.key)
        #expect(row("d", .video, "Zombie").key != song.key)
        #expect(row("d", .video, "Zombie").key != row("e", .video, "Zombie").key)
    }
}
