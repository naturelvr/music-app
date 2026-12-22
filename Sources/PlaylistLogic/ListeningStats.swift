import Foundation

/// Settings > Your listening (0.23.0): totals and rankings from the play history, which keeps one
/// row per song (play count and last play; newest 500 songs). Pure, Foundation only: tested on
/// Ubuntu (`Tests/PlaylistLogicTests`).
enum ListeningStats {
    struct Song: Equatable {
        let id: String
        let artist: String
        let playCount: Int
        let lastPlayed: Date
    }

    struct Artist: Equatable {
        /// As first seen (the most recently played song's spelling).
        let name: String
        let plays: Int
        /// The artist's most played song (ties: the latest played), for the tile's cover.
        let topSongID: String
    }

    static func totalPlays(_ songs: [Song]) -> Int {
        songs.reduce(0) { $0 + max($1.playCount, 0) }
    }

    /// Newest first.
    static func recent(_ songs: [Song], limit: Int? = nil) -> [Song] {
        let sorted = songs.sorted { $0.lastPlayed > $1.lastPlayed }
        return limit.map { Array(sorted.prefix($0)) } ?? sorted
    }

    /// Most plays first; ties: the latest played first.
    static func mostPlayed(_ songs: [Song], limit: Int) -> [Song] {
        Array(songs.sorted { lhs, rhs in
            lhs.playCount != rhs.playCount ? lhs.playCount > rhs.playCount : lhs.lastPlayed > rhs.lastPlayed
        }.prefix(limit))
    }

    /// Home's "On repeat": the most played of the songs played lately, each at least twice.
    static func onRepeat(_ songs: [Song], now: Date, days: Int = 30, limit: Int = 4) -> [Song] {
        let since = now.addingTimeInterval(-Double(days) * 24 * 60 * 60)
        return mostPlayed(songs.filter { $0.playCount >= 2 && $0.lastPlayed >= since }, limit: limit)
    }

    /// Artists by the sum of their songs' plays; ties: the latest played first. The name is
    /// matched trimmed and case-insensitively ("Arctic Monkeys" = "arctic monkeys "); a song
    /// credited "A, B" counts for one artist named "A, B" (the history keeps names only).
    /// Empty names are skipped.
    static func topArtists(_ songs: [Song], limit: Int) -> [Artist] {
        struct Group {
            var name: String
            var plays: Int
            var latest: Date
            var top: Song
        }
        var groups: [String: Group] = [:]
        for song in recent(songs) {
            let name = song.artist.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let key = name.lowercased()
            if var group = groups[key] {
                group.plays += max(song.playCount, 0)
                if song.playCount > group.top.playCount { group.top = song }
                groups[key] = group
            } else {
                groups[key] = Group(name: name, plays: max(song.playCount, 0), latest: song.lastPlayed, top: song)
            }
        }
        let ranked = groups.values.sorted { lhs, rhs in
            lhs.plays != rhs.plays ? lhs.plays > rhs.plays : lhs.latest > rhs.latest
        }
        return ranked.prefix(limit).map { Artist(name: $0.name, plays: $0.plays, topSongID: $0.top.id) }
    }
}
