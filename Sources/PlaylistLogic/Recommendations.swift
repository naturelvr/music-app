import Foundation

/// Seeds for a playlist's "Recommended songs" (Flow 2). Pure; tested on Ubuntu with a seeded
/// random generator. Seeds are video ids; the app fetches each seed's radio (`YTMusicRadio`).
enum RecommendationSeeds {
    static let maxSeeds = 3
    /// "the last ~20 recent plays + liked songs".
    static let recentWindow = 20
    static let likedWindow = 20

    /// Empty playlist: up to 3 seeds at random among the last ~20 recent plays and the newest
    /// ~20 liked songs, weighted toward recent: a recent play at rank i weighs (20 - i) * 2,
    /// a liked song at rank i weighs (20 - i). A song in both counts once with its larger
    /// weight. Both lists are newest first.
    static func forEmptyPlaylist<G: RandomNumberGenerator>(recentPlays: [String], liked: [String],
                                                           using rng: inout G) -> [String] {
        var weights: [String: Double] = [:]
        var order: [String] = []
        func offer(_ id: String, _ w: Double) {
            if let old = weights[id] {
                weights[id] = max(old, w)
            } else {
                weights[id] = w
                order.append(id)
            }
        }
        for (i, id) in recentPlays.prefix(recentWindow).enumerated() { offer(id, Double(recentWindow - i) * 2) }
        for (i, id) in liked.prefix(likedWindow).enumerated() { offer(id, Double(likedWindow - i)) }
        return weightedPick(order.map { ($0, weights[$0]!) }, count: maxSeeds, using: &rng)
    }

    /// Playlist with songs: up to 3 random songs of the playlist, preferring the most recently
    /// added (newest first; rank i of n weighs n - i).
    static func forPlaylist<G: RandomNumberGenerator>(songsNewestFirst: [String], using rng: inout G) -> [String] {
        let unique = PlaylistEditing.deduplicated(songsNewestFirst) { $0 }
        let n = unique.count
        return weightedPick(unique.enumerated().map { ($1, Double(n - $0)) }, count: maxSeeds, using: &rng)
    }

    /// Weighted sampling without replacement. Fewer candidates than `count`: all of them.
    static func weightedPick<G: RandomNumberGenerator>(_ candidates: [(String, Double)], count: Int,
                                                       using rng: inout G) -> [String] {
        var pool = candidates.filter { $0.1 > 0 }
        var picked: [String] = []
        while picked.count < count, !pool.isEmpty {
            let total = pool.reduce(0) { $0 + $1.1 }
            var r = Double.random(in: 0..<total, using: &rng)
            var index = pool.count - 1
            for (i, c) in pool.enumerated() {
                if r < c.1 { index = i; break }
                r -= c.1
            }
            picked.append(pool.remove(at: index).0)
        }
        return picked
    }
}

/// Merging seed radios into the recommendation list (Flows 2 and 3). Pure; tested on Ubuntu.
enum RecommendationMerge {
    /// Rows shown on the page (and the Refresh unit).
    static let pageSize = 6
    /// Pool kept for Refresh and for replacing added rows.
    static let poolSize = 24
    /// Seeds are picked again once the playlist changed by this many songs.
    static let seedRecomputeAfter = 2

    /// Round-robin over the radios (first of each, then second of each, ...), without songs
    /// whose key is in `excluding` (already in the playlist, the seeds themselves), without
    /// duplicates, at most `limit`.
    static func interleave<T>(_ lists: [[T]], excluding: Set<String>, limit: Int = poolSize,
                              key: (T) -> String) -> [T] {
        var seen = excluding
        var out: [T] = []
        let longest = lists.map(\.count).max() ?? 0
        for i in 0..<longest {
            for list in lists where i < list.count {
                let item = list[i]
                guard seen.insert(key(item)).inserted else { continue }
                out.append(item)
                if out.count == limit { return out }
            }
        }
        return out
    }
}

/// The six shown rows plus the pool behind them. Pure value type; tested on Ubuntu.
struct RecommendationList<T> {
    private(set) var shown: [T]
    /// Not shown yet, in order; the next row comes from its front.
    private(set) var reserve: [T]
    private let key: (T) -> String

    init(pool: [T], pageSize: Int = RecommendationMerge.pageSize, key: @escaping (T) -> String) {
        self.key = key
        shown = Array(pool.prefix(pageSize))
        reserve = Array(pool.dropFirst(pageSize))
    }

    var isEmpty: Bool { shown.isEmpty }
    var keys: [String] { shown.map(key) }

    /// A song was added to the playlist: its row leaves and the next reserve song takes its
    /// place at the bottom. Returns false if it was not shown.
    @discardableResult
    mutating func take(_ id: String) -> Bool {
        reserve.removeAll { key($0) == id }
        guard let index = shown.firstIndex(where: { key($0) == id }) else { return false }
        shown.remove(at: index)
        if !reserve.isEmpty { shown.append(reserve.removeFirst()) }
        return true
    }

    /// New seeds gave a new pool: the shown rows stay, the reserve becomes the new pool minus the
    /// shown rows and `excluding` (songs in the playlist).
    mutating func replaceReserve(with pool: [T], excluding: Set<String>) {
        let skip = excluding.union(shown.map(key))
        reserve = pool.filter { !skip.contains(key($0)) }
        while shown.count < RecommendationMerge.pageSize, !reserve.isEmpty {
            shown.append(reserve.removeFirst())
        }
    }

    /// Drop songs that are now in the playlist (added elsewhere), refilling from the reserve.
    mutating func removeAll(in ids: Set<String>) {
        // Reserve first, so a removed row is never refilled with a song that is also gone.
        reserve.removeAll { ids.contains(key($0)) }
        for id in shown.map(key) where ids.contains(id) { take(id) }
    }
}

/// Counts playlist changes since the seeds were picked (Flow 3: recompute after 2 or more).
struct SeedFreshness: Equatable {
    private(set) var changes = 0

    mutating func playlistChanged(by count: Int = 1) { changes += max(count, 0) }
    var needsNewSeeds: Bool { changes >= RecommendationMerge.seedRecomputeAfter }
    mutating func seedsPicked() { changes = 0 }
}

/// Fallback radio seeds for a new install (no plays, no likes). Tried in order until one radio
/// returns songs. Documented in HISTORY.md (0.15.0).
enum FallbackSeeds {
    /// Queen, "Bohemian Rhapsody" (fJ9rUzIMcZQ), then Rick Astley, "Never Gonna Give You Up"
    /// (dQw4w9WgXcQ): two long-lived, very widely played uploads.
    static let all = ["fJ9rUzIMcZQ", "dQw4w9WgXcQ"]
}
