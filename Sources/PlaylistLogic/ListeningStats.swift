import Foundation

/// Home's On repeat, from one row per song (the play history). Pure, Foundation only: tested on Ubuntu
/// (`Tests/PlaylistLogicTests`).
enum ListeningStats {
    struct Song: Equatable {
        let id: String
        let artist: String
        let playCount: Int
        let lastPlayed: Date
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
}
