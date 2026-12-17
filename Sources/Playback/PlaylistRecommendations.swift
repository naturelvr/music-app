import Foundation
import Observation

/// "Recommended songs" on a playlist page (Flows 2 and 3, 0.15.0). No login, so no personal
/// YouTube feed: our own radio (`YTMusicRadio`) for up to 3 seed songs, merged and filtered.
/// - Empty playlist: seeds from my recent plays and liked songs (weighted toward recent).
/// - Playlist with songs: seeds from its songs (preferring the newest added).
/// - Nothing at all (new install): `FallbackSeeds`, tried in order until a radio returns songs.
/// 6 rows shown, a pool of ~24 behind them. Fetches never block the UI; one state per playlist,
/// kept while the app runs (reopening a page shows the same rows).
@MainActor
@Observable
final class PlaylistRecommendations {
    struct State {
        var list: RecommendationList<Song>?
        var loading = false
        var failed = false
        var seeds: [String] = []
        var freshness = SeedFreshness()
        /// Bumped by Refresh, so the rows cross-fade as a whole.
        var generation = 0
        /// A newer fetch replaces an older one's result.
        var request = 0
    }

    private(set) var states: [UUID: State] = [:]

    // Debug screen ("Playlists" section).
    private(set) var lastSeeds: [String] = []
    private(set) var lastFetch: Date?
    private(set) var lastCount = 0
    private(set) var lastNote = "none yet"
    /// Which fallback seed was used last (new install), or nil.
    private(set) var lastFallback: String?

    @ObservationIgnored private let radio: any SongRadio
    @ObservationIgnored private let history: PlayHistory
    @ObservationIgnored private let likes: LikedSongs
    @ObservationIgnored private let playlists: Playlists
    @ObservationIgnored private let metrics: Metrics

    init(radio: any SongRadio, history: PlayHistory, likes: LikedSongs, playlists: Playlists, metrics: Metrics) {
        self.radio = radio
        self.history = history
        self.likes = likes
        self.playlists = playlists
        self.metrics = metrics
    }

    func state(_ id: UUID) -> State { states[id] ?? State() }
    func shown(_ id: UUID) -> [Song] { states[id]?.list?.shown ?? [] }

    /// Page appeared: load once.
    func ensureLoaded(_ id: UUID) {
        guard states[id]?.list == nil, states[id]?.loading != true, states[id]?.failed != true else { return }
        fetch(id, replaceShown: true)
    }

    /// "Refresh": new seeds, all 6 rows replaced (the page cross-fades on `generation`).
    func refresh(_ id: UUID) {
        fetch(id, replaceShown: true)
    }

    /// Flow 3: a recommended song was added. Its row leaves, the next pool song takes its place
    /// at the bottom. After 2 or more playlist changes, new seeds refill the pool in the background.
    func songAdded(_ videoID: String, to id: UUID) {
        var s = state(id)
        s.list?.take(videoID)
        s.freshness.playlistChanged()
        states[id] = s
        refreshSeedsIfNeeded(id)
    }

    /// The playlist changed elsewhere (another sheet added or removed songs).
    func playlistChanged(_ id: UUID, by count: Int = 1) {
        var s = state(id)
        if let playlist = playlists.playlist(id) {
            s.list?.removeAll(in: Set(playlist.songs.map(\.videoId)))
        }
        s.freshness.playlistChanged(by: count)
        states[id] = s
        refreshSeedsIfNeeded(id)
    }

    /// Debug "Clear all playlists".
    func clear() {
        states = [:]
    }

    // MARK: Fetching

    private func refreshSeedsIfNeeded(_ id: UUID) {
        guard state(id).freshness.needsNewSeeds, !state(id).loading else { return }
        fetch(id, replaceShown: false)
    }

    /// `replaceShown`: Refresh / first load (shimmer, then 6 new rows). Otherwise only the pool
    /// behind the shown rows changes.
    private func fetch(_ id: UUID, replaceShown: Bool) {
        guard let playlist = playlists.playlist(id) else { return }
        var s = state(id)
        s.request += 1
        let request = s.request
        let inPlaylist = Set(playlist.songs.map(\.videoId))
        var rng = SystemRandomNumberGenerator()
        let seeds: [String]
        if playlist.songs.isEmpty {
            seeds = RecommendationSeeds.forEmptyPlaylist(recentPlays: history.entries.map(\.videoID),
                                                         liked: likes.entries.map(\.videoID), using: &rng)
        } else {
            seeds = RecommendationSeeds.forPlaylist(songsNewestFirst: playlist.songs.map(\.videoId), using: &rng)
        }
        s.seeds = seeds
        s.freshness.seedsPicked()
        if replaceShown {
            s.loading = true
            s.failed = false
        }
        states[id] = s
        lastSeeds = seeds.isEmpty ? ["(none: fallback)"] : seeds
        metrics.recordQueueEvent("Recommendations for \(playlist.name): seeds \(seeds.isEmpty ? "none, fallback" : seeds.joined(separator: ", "))")

        let radio = self.radio
        Task { [weak self] in
            let outcome: Outcome
            if seeds.isEmpty {
                outcome = await Self.fallbackPool(radio: radio, excluding: inPlaylist)
            } else {
                outcome = await Self.pool(radio: radio, seeds: seeds, excluding: inPlaylist.union(seeds))
            }
            self?.finish(id, request: request, replaceShown: replaceShown, outcome: outcome)
        }
    }

    private func finish(_ id: UUID, request: Int, replaceShown: Bool, outcome: Outcome) {
        guard var s = states[id], s.request == request else { return }
        // Songs added while the request ran must not come back.
        let inPlaylist = Set(playlists.playlist(id)?.songs.map(\.videoId) ?? [])
        let pool = outcome.songs.filter { !inPlaylist.contains($0.videoID) }
        lastFetch = Date()
        lastCount = pool.count
        lastNote = outcome.note
        if outcome.fallback != nil { lastFallback = outcome.fallback }
        metrics.recordQueueEvent("Recommendations: \(pool.count) songs (\(outcome.note))")
        if replaceShown {
            s.loading = false
            s.failed = pool.isEmpty
            s.list = pool.isEmpty ? nil : RecommendationList(pool: pool, key: \.videoID)
            s.generation += 1
        } else if !pool.isEmpty {
            if s.list == nil {
                s.list = RecommendationList(pool: pool, key: \.videoID)
            } else {
                s.list?.replaceReserve(with: pool, excluding: inPlaylist)
            }
        }
        states[id] = s
    }

    // MARK: Network (off the main actor)

    struct Outcome: Sendable {
        var songs: [Song]
        var note: String
        var fallback: String?
    }

    /// Each seed's radio in parallel (first page; a second page when the first has fewer than 8
    /// new songs, as YouTube Music often sends only the seed in the first one), then merged.
    nonisolated private static func pool(radio: any SongRadio, seeds: [String], excluding: Set<String>) async -> Outcome {
        let lists = await withTaskGroup(of: (Int, [Song], String).self) { group in
            for (i, seed) in seeds.enumerated() {
                group.addTask {
                    let (songs, note) = await Self.radioSongs(radio: radio, seed: seed, excluding: excluding)
                    return (i, songs, note)
                }
            }
            var out: [(Int, [Song], String)] = []
            for await r in group { out.append(r) }
            return out.sorted { $0.0 < $1.0 }
        }
        let merged = RecommendationMerge.interleave(lists.map(\.1), excluding: excluding, key: \.videoID)
        return Outcome(songs: merged, note: lists.map(\.2).joined(separator: "; "))
    }

    /// New install: the documented fallback seeds, in order, until one radio returns songs.
    nonisolated private static func fallbackPool(radio: any SongRadio, excluding: Set<String>) async -> Outcome {
        var notes: [String] = []
        for seed in FallbackSeeds.all {
            let (songs, note) = await Self.radioSongs(radio: radio, seed: seed, excluding: excluding.union([seed]))
            notes.append(note)
            if !songs.isEmpty {
                let merged = RecommendationMerge.interleave([songs], excluding: excluding.union([seed]), key: \.videoID)
                return Outcome(songs: merged, note: "fallback seed \(seed) used; " + notes.joined(separator: "; "),
                               fallback: seed)
            }
        }
        return Outcome(songs: [], note: "no fallback seed returned songs; " + notes.joined(separator: "; "),
                       fallback: "none worked")
    }

    nonisolated private static func radioSongs(radio: any SongRadio, seed: String,
                                               excluding: Set<String>) async -> ([Song], String) {
        do {
            let first = try await radio.radio(for: seed)
            var songs = first.songs
            var pages = 1
            let fresh = songs.filter { !excluding.contains($0.videoID) && $0.videoID != seed }.count
            if fresh < 8, let token = first.continuation {
                if let next = try? await radio.more(for: seed, continuation: token) {
                    songs += next.songs
                    pages += 1
                }
            }
            let kept = songs.filter { !excluding.contains($0.videoID) && $0.videoID != seed }
            return (kept, "\(seed): \(kept.count) from \(pages) page\(pages == 1 ? "" : "s")")
        } catch {
            let detail = (error as? SearchError)?.detail ?? String(describing: error)
            return ([], "\(seed): failed (\(detail))")
        }
    }
}
