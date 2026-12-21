import Foundation
import Testing
@testable import PlaylistLogic

private let t0 = Date(timeIntervalSince1970: 1_000_000)
private func song(_ id: String, _ artist: String, plays: Int, minutesAgo: Double) -> ListeningStats.Song {
    ListeningStats.Song(id: id, artist: artist, playCount: plays, lastPlayed: t0.addingTimeInterval(-minutesAgo * 60))
}

@Suite("Listening stats")
struct ListeningStatsTests {
    let songs = [
        song("a", "Arctic Monkeys", plays: 3, minutesAgo: 1),
        song("b", "The Neighbourhood", plays: 12, minutesAgo: 5),
        song("c", "arctic monkeys ", plays: 10, minutesAgo: 30),
        song("d", "Tame Impala", plays: 1, minutesAgo: 2),
        song("e", "", plays: 50, minutesAgo: 60),
    ]

    @Test func totalsCountEveryPlay() {
        #expect(ListeningStats.totalPlays(songs) == 76)
        #expect(ListeningStats.totalPlays([]) == 0)
    }

    @Test func recentIsNewestFirst() {
        #expect(ListeningStats.recent(songs, limit: 3).map(\.id) == ["a", "d", "b"])
        #expect(ListeningStats.recent(songs).count == 5)
    }

    @Test func mostPlayedBreaksTiesByLatest() {
        let tied = [song("x", "A", plays: 5, minutesAgo: 10), song("y", "B", plays: 5, minutesAgo: 1)]
        #expect(ListeningStats.mostPlayed(tied, limit: 2).map(\.id) == ["y", "x"])
        #expect(ListeningStats.mostPlayed(songs, limit: 2).map(\.id) == ["e", "b"])
    }

    @Test func topArtistsMergeNamesAndSkipEmpty() {
        let artists = ListeningStats.topArtists(songs, limit: 5)
        #expect(artists.map(\.name) == ["Arctic Monkeys", "The Neighbourhood", "Tame Impala"])
        #expect(artists.map(\.plays) == [13, 12, 1])
        // The most played of Arctic Monkeys' songs gives the cover.
        #expect(artists.first?.topSongID == "c")
    }

    @Test func topArtistsTiesGoToTheLatestPlayed() {
        let tied = [song("x", "Old", plays: 4, minutesAgo: 50), song("y", "New", plays: 4, minutesAgo: 3)]
        #expect(ListeningStats.topArtists(tied, limit: 2).map(\.name) == ["New", "Old"])
        #expect(ListeningStats.topArtists(tied, limit: 1).count == 1)
    }
}
