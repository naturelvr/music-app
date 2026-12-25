import Foundation
import Observation
import SwiftUI
import UIKit

/// Home's mixes (0.45.0), kept on the phone (`Mixes.json` in Caches). New ones are made once a day,
/// the first time the app is opened after 4 in the morning; the old ones stay until then and when
/// YouTube doesn't answer. What is in them: `MixRules`.
@MainActor
@Observable
final class Mixes {
    /// Listening mixes, then artist mixes.
    private(set) var all: [Mix] = []
    /// The first ones ever are on their way (grey covers).
    private(set) var isMakingFirst = false
    /// The playlists made with "+", by mix.
    private var playlistIDs: [UUID: UUID] = [:]

    @ObservationIgnored private var made: Date?
    /// False: YouTube didn't answer for some of today's; they are tried again.
    @ObservationIgnored private var isComplete = true
    @ObservationIgnored private var isMaking = false
    @ObservationIgnored private var lastTry: Date?
    /// Artists were picked while mixes were being made.
    @ObservationIgnored private var makesOnceMore = false
    /// Counts sign-outs: mixes begun before one don't come in after it.
    @ObservationIgnored private var signOuts = 0
    @ObservationIgnored private let maker: MixMaker
    @ObservationIgnored private let history: PlayHistory
    @ObservationIgnored private let likes: LikedSongs
    @ObservationIgnored private let collections: SavedCollections
    @ObservationIgnored private let playlists: Playlists
    @ObservationIgnored private let metrics: Metrics

    /// Between two tries.
    private static let pause: TimeInterval = 10 * 60
    /// Also Settings > Storage, as `HomeFeedStore.cacheURL`.
    nonisolated static var cacheURL: URL { URL.cachesDirectory.appending(path: "Mixes.json") }

    private struct Cache: Codable {
        var made: Date
        var isComplete: Bool
        var mixes: [Mix]
        var playlistIDs: [UUID: UUID]
    }

    init(radio: any SongRadio, history: PlayHistory, likes: LikedSongs, collections: SavedCollections,
         playlists: Playlists, metrics: Metrics) {
        maker = MixMaker(radio: radio)
        self.history = history
        self.likes = likes
        self.collections = collections
        self.playlists = playlists
        self.metrics = metrics
        if let data = try? Data(contentsOf: Self.cacheURL), let cache = try? JSONDecoder().decode(Cache.self, from: data) {
            all = cache.mixes
            made = cache.made
            isComplete = cache.isComplete
            playlistIDs = cache.playlistIDs
        }
    }

    // MARK: "+"

    /// Until the playlist is deleted in Library.
    func isKept(_ mix: Mix) -> Bool {
        playlistIDs[mix.id].flatMap { playlists.playlist($0) } != nil
    }

    /// The mix's songs as one of my playlists.
    func keep(_ mix: Mix) {
        guard !isKept(mix) else { return }
        let playlist = playlists.create(named: MixStrings.playlistName(mix))
        playlists.addAll(mix.songs, to: playlist.id)
        playlistIDs[mix.id] = playlist.id
        save()
        note("kept as \(playlist.name)")
    }

    // MARK: Once a day

    /// The app came to the front (and at launch).
    func refreshIfDue() {
        guard !isMaking, history.isLoaded, likes.isLoaded, collections.isLoaded else { return }
        let now = Date()
        let isToday = made.map { MixRules.day($0) == MixRules.day(now) } ?? false
        guard all.isEmpty || !isToday || !isComplete else { return }
        if let lastTry, now.timeIntervalSince(lastTry) < Self.pause { return }
        isMaking = true
        Task {
            await make(now)
            isMaking = false
            isMakingFirst = false
            if makesOnceMore {
                makesOnceMore = false
                artistsPicked()
            }
        }
    }

    /// "Pick a few artists" (0.53.0): their mixes now, not tomorrow. Today's others stay.
    func artistsPicked() {
        guard !isMaking else {
            makesOnceMore = true
            return
        }
        isComplete = false
        lastTry = nil
        refreshIfDue()
    }

    private func make(_ now: Date) async {
        let signOuts = signOuts
        await history.listening.refresh(history, likes: likes)
        let input = gathered()
        guard input.isEnough else { return }
        lastTry = now
        if all.isEmpty {
            isMakingFirst = true
        } else {
            // The app's start and the first song go first.
            try? await Task.sleep(for: .seconds(3))
        }

        let old = all
        let today = old.filter { MixRules.day($0.made) == MixRules.day(now) }
        let keptListening = today.filter { $0.kind == .listening }
        let listening = await maker.listening(input, having: keptListening, now: now)
        guard signOuts == self.signOuts else { return }
        let first = Self.filled(keptListening + listening.mixes, failed: listening.failed, from: old, .listening)
        if old.isEmpty, !first.isEmpty { withAnimation(.easeOut(duration: 0.3)) { all = first } }

        let keptArtists = today.filter { $0.kind == .artist }
        let artists = await maker.artists(input, listening: first, having: keptArtists, now: now)
        guard signOuts == self.signOuts else { return }
        let second = Self.filled(keptArtists + artists.mixes, failed: artists.failed, from: old, .artist)

        for line in listening.notes + artists.notes { note(line) }
        let failed = listening.failed + artists.failed
        if failed > 0 {
            // Left the app half-way: again the next time it is opened.
            if UIApplication.shared.applicationState == .background { lastTry = nil }
            if listening.isOffline || artists.isOffline {
                LoadAgain.shared.whenOnline("mixes") { [self] in
                    lastTry = nil
                    refreshIfDue()
                }
            }
        }
        guard !(listening.mixes.isEmpty && artists.mixes.isEmpty) else {
            isComplete = failed == 0
            note("nothing new, \(failed) failed")
            return
        }
        withAnimation(.easeOut(duration: 0.3)) { all = first + second }
        made = now
        isComplete = failed == 0
        // A page of yesterday's mix may still be open.
        let shown = Set((old + all).map(\.id))
        playlistIDs = playlistIDs.filter { shown.contains($0.key) }
        save()
        note("\(listening.mixes.count) from the listening, \(artists.mixes.count) of artists, \(failed) failed, \(all.count) on Home")
    }

    /// Signed out (0.54.0): they were made from what this person hears.
    func removeAll() {
        signOuts += 1
        all = []
        made = nil
        lastTry = nil
        playlistIDs = [:]
        try? FileManager.default.removeItem(at: Self.cacheURL)
    }

    private func gathered() -> MixMaker.Input {
        // Newest first.
        let everything = history.listening.report(.allTime, history, likes: likes).songs
        let lastPlayed = Dictionary(everything.map { (SameSong.artistKey($0.artist), $0.lastPlayed) }, uniquingKeysWith: max)
        return MixMaker.Input(
            recent: history.listening.report(.month, history, likes: likes).songs,
            known: everything.map(\.song) + likes.entries.map(\.song),
            followed: collections.artists.map {
                MixMaker.FollowedArtist(id: $0.id, name: $0.name, photoURL: $0.photoURL,
                                        lastPlayed: lastPlayed[SameSong.artistKey($0.name)])
            })
    }

    /// Where YouTube didn't answer, a mix from before stays.
    private static func filled(_ mixes: [Mix], failed: Int, from old: [Mix], _ kind: Mix.Kind) -> [Mix] {
        let names = Set(mixes.map(\.artistKey))
        return mixes + old.filter { $0.kind == kind && !names.contains($0.artistKey) }.prefix(failed)
    }

    private func save() {
        guard let made else { return }
        do {
            let cache = Cache(made: made, isComplete: isComplete, mixes: all, playlistIDs: playlistIDs)
            try JSONEncoder().encode(cache).write(to: Self.cacheURL, options: .atomic)
        } catch {
            note("not saved: \(error.localizedDescription)")
        }
    }

    private func note(_ line: String) {
        metrics.recordQueueEvent("Mixes: " + line)
    }
}
