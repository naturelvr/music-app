import Foundation
import Observation

/// Home, with the iPhone's rules (`Sources/UI/Home/HomeScreen.swift`, `Sources/Playback/Mixes.swift`): recently played, the mixes
/// and On repeat; New releases until there are mixes. Mixes aren't in the account: each device makes its own, once a day.
@MainActor
final class Home {
    private let host: Host
    private let book: SongBook
    private let library: Library
    private let file: URL
    private lazy var maker = MixMaker(radio: YTMusicRadio())
    private lazy var feed = HomeFeedStore(metrics: Metrics())
    private lazy var history = PlayHistory()
    private lazy var likes = LikedSongs()

    nonisolated init(host: Host, book: SongBook, library: Library, folder: URL) {
        self.host = host
        self.book = book
        self.library = library
        file = folder.appending(path: "mixes.json")
    }

    // MARK: The page

    private static let recentShown = 12
    private var isShown = false

    /// Someone is signed in and their library is here.
    func show() {
        history.entries = library.contents.history
        likes.entries = library.contents.liked
        if !isShown {
            isShown = true
            loadMixes()
        }
        tell()
        makeMixesIfDue()
    }

    private func tell() {
        guard isShown else { return }
        let liked = library.likedIDs
        let groups = SameSong.groups(history.entries, key: { SameSong.key(title: $0.title, artist: $0.artist, album: $0.album) },
                                     isLiked: { liked.contains($0.videoID) })
        func card(_ song: Song, copies: [String]) -> [String: Any] {
            book.row(song).merging(["title": HomeLayout.shortTitle(song.title), "ids": copies,
                                    "covers": book.covers(song.artworkURL?.absoluteString, width: 184)]) { $1 }
        }
        func card(_ group: SameSong.Group<PlayHistory.Entry>) -> [String: Any] { card(group.shown.song, copies: group.copies.map(\.videoID)) }
        let byID = Dictionary(groups.map { ($0.shown.videoID, $0) }) { first, _ in first }
        let songs = groups.map { group in
            ListeningStats.Song(id: group.shown.videoID, artist: group.shown.artist, playCount: group.copies.reduce(0) { $0 + $1.playCount },
                                lastPlayed: group.copies.map(\.lastPlayed).max() ?? group.shown.lastPlayed)
        }
        let onRepeat = ListeningStats.onRepeat(songs, now: .now).compactMap { byID[$0.id] }.map { card($0) }
        host.send(["type": "home", "recent": groups.prefix(Self.recentShown).map { card($0) }, "onRepeat": onRepeat,
                   "start": onRepeat.isEmpty ? start().map { card($0, copies: [$0.videoID]) } : [],
                   "mixes": mixes.map { mix in
                       ["id": mix.id.uuidString, "title": mix.artist, "line": Self.line(mix)].merging(pictures(mix, width: 184)) { $1 }
                   },
                   "isMaking": isMakingFirst, "releases": releases(), "problem": problem,
                   "isLoading": showsReleases && feed.releases.isEmpty && feed.status == .loading,
                   "isEmpty": library.canChange && history.entries.isEmpty && library.contents.artists.isEmpty])
    }

    /// Of the followed artists' mixes, until there is an On repeat.
    private func start() -> [Song] {
        let own = mixes.filter { $0.kind == .artist }
        let songs = Dictionary(own.flatMap(\.songs).map { ($0.videoID, $0) }) { first, _ in first }
        return StartSongs.pick(own.map { mix in .init(artistKey: mix.artistKey, songs: mix.songs.map { MixSong($0) }) }).compactMap { songs[$0] }
    }

    // MARK: New releases

    private var showsReleases: Bool { mixes.isEmpty && !isMakingFirst }
    private var isWatching = false

    private func releases() -> [[String: Any]] {
        guard showsReleases else { return [] }
        for release in feed.releases {
            let tile = BrowseRelease(id: release.id, title: release.title, kind: .album, year: nil, artworkURL: release.artworkURL)
            book.keep(.album(SearchAlbum(release: tile, artist: HomeLayout.artist(of: release.subtitle), artistID: nil, isExplicit: false)))
        }
        return feed.releases.map { ["id": $0.id, "title": HomeLayout.shortTitle($0.title), "line": HomeLayout.artist(of: $0.subtitle),
                                    "covers": book.covers($0.artworkURL, width: 184)] }
    }

    private var problem: String {
        guard showsReleases, history.entries.isEmpty, case let .failed(text) = feed.status else { return "" }
        return text
    }

    private func loadReleases() {
        if !isWatching { watch() }
        feed.refreshIfStale()
    }

    private func watch() {
        isWatching = true
        withObservationTracking { _ = (feed.releases, feed.status) } onChange: { [self] in
            Task { @MainActor in
                watch()
                tell()
            }
        }
    }

    func again() { feed.refresh() }

    // MARK: Mixes

    private(set) var mixes: [Mix] = []
    private var made: Date?
    /// False: YouTube didn't answer for some of today's; they are tried again.
    private var isComplete = true
    private var isMaking = false
    /// The first ones ever are on their way (grey covers).
    private var isMakingFirst = false
    private var lastTry: Date?
    /// Artists were picked meanwhile.
    private var makesOnceMore = false
    /// Counts sign-outs: mixes begun before one don't come in after it.
    private var round = 0
    private static let pause: TimeInterval = 10 * 60

    private struct Saved: Codable {
        var made: Date
        var isComplete: Bool
        var mixes: [Mix]
    }

    /// "with The Cranberries" (`Sources/UI/Home/MixStrings.swift`).
    private static func line(_ mix: Mix) -> String {
        guard mix.kind == .listening, let other = mix.others.first else { return "Artist mix" }
        return "with " + other
    }

    /// On its page: "with The Cranberries, No Doubt and more".
    static func pageLine(_ mix: Mix) -> String {
        guard mix.kind == .listening, !mix.others.isEmpty else { return "Artist mix" }
        return "with " + mix.others.prefix(2).joined(separator: ", ") + (mix.others.count > 2 ? " and more" : "")
    }

    func pictures(_ mix: Mix, width: Double) -> [String: Any] {
        mix.covers.count == 4 ? ["covers": [String](), "grid": mix.covers.map { book.covers($0, width: width / 2) }]
            : ["covers": book.covers(mix.covers.first, width: width)]
    }

    private func loadMixes() {
        guard let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        (mixes, made, isComplete) = (saved.mixes, saved.made, saved.isComplete)
    }

    /// The first time Vela is used after 4 in the morning.
    func makeMixesIfDue() {
        guard isShown, !isMaking else { return }
        let now = Date.now
        let isToday = made.map { MixRules.day($0) == MixRules.day(now) } ?? false
        guard mixes.isEmpty || !isToday || !isComplete else { return }
        if let lastTry, now.timeIntervalSince(lastTry) < Self.pause { return }
        isMaking = true
        let round = round
        Task {
            await make(now, round)
            isMaking = false
            guard round == self.round else { return makeMixesIfDue() }
            isMakingFirst = false
            if mixes.isEmpty { loadReleases() }
            tell()
            if makesOnceMore { artistsPicked() }
        }
    }

    /// Artists were picked: their mixes are made at once, also when today's are there.
    func artistsPicked() {
        makesOnceMore = isMaking
        guard !isMaking else { return }
        isComplete = false
        lastTry = nil
        makeMixesIfDue()
    }

    private func make(_ now: Date, _ round: Int) async {
        history.log.all = library.contents.playLines
        await history.listening.refresh(history, likes: likes)
        let input = gathered()
        guard round == self.round, input.isEnough else { return }
        lastTry = now
        if mixes.isEmpty {
            isMakingFirst = true
            tell()
        } else {
            // The start and the first song go first.
            try? await Task.sleep(for: .seconds(3))
        }
        let old = mixes
        let today = old.filter { MixRules.day($0.made) == MixRules.day(now) }
        let keptListening = today.filter { $0.kind == .listening }
        let listening = await maker.listening(input, having: keptListening, now: now)
        guard round == self.round else { return }
        let first = Self.filled(keptListening + listening.mixes, failed: listening.failed, from: old, .listening)
        if old.isEmpty, !first.isEmpty {
            mixes = first
            tell()
        }
        let keptArtists = today.filter { $0.kind == .artist }
        let artists = await maker.artists(input, listening: first, having: keptArtists, now: now)
        guard round == self.round else { return }
        let second = Self.filled(keptArtists + artists.mixes, failed: artists.failed, from: old, .artist)
        for line in listening.notes + artists.notes { Log.write("mixes: " + line) }
        let failed = listening.failed + artists.failed
        if failed > 0, listening.isOffline || artists.isOffline {
            LoadAgain.shared.whenOnline("mixes") { [self] in
                lastTry = nil
                makeMixesIfDue()
            }
        }
        guard !(listening.mixes.isEmpty && artists.mixes.isEmpty) else {
            isComplete = failed == 0
            return Log.write("mixes: nothing new, \(failed) failed")
        }
        mixes = first + second
        made = now
        isComplete = failed == 0
        if let data = try? JSONEncoder().encode(Saved(made: now, isComplete: isComplete, mixes: mixes)) { Private.write(data, to: file) }
        Log.write("mixes: \(listening.mixes.count) from the listening, \(artists.mixes.count) of artists, \(failed) failed")
    }

    private func gathered() -> MixMaker.Input {
        let everything = history.listening.report(.allTime, history, likes: likes).songs
        let lastPlayed = Dictionary(everything.map { (SameSong.artistKey($0.artist), $0.lastPlayed) }, uniquingKeysWith: max)
        return MixMaker.Input(
            recent: history.listening.report(.month, history, likes: likes).songs,
            known: everything.map(\.song) + likes.entries.map(\.song),
            followed: library.contents.artists.sorted { $0.savedAt > $1.savedAt }.map {
                MixMaker.FollowedArtist(id: $0.id, name: $0.name, photoURL: $0.photoURL, lastPlayed: lastPlayed[SameSong.artistKey($0.name)])
            })
    }

    /// Where YouTube didn't answer, a mix from before stays.
    private static func filled(_ mixes: [Mix], failed: Int, from old: [Mix], _ kind: Mix.Kind) -> [Mix] {
        let names = Set(mixes.map(\.artistKey))
        return mixes + old.filter { $0.kind == kind && !names.contains($0.artistKey) }.prefix(failed)
    }

    /// Signed out: nothing of this person stays.
    func clear() {
        round += 1
        isShown = false
        isMakingFirst = false
        makesOnceMore = false
        (mixes, made, isComplete, lastTry) = ([], nil, true, nil)
        history.entries = []
        history.log.all = ""
        history.listening.removeAll()
        likes.entries = []
        try? FileManager.default.removeItem(at: file)
        host.send(["type": "home", "recent": [Any](), "onRepeat": [Any](), "start": [Any](), "mixes": [Any](), "isMaking": false, "releases": [Any](), "problem": "",
                   "isLoading": false, "isEmpty": false])
    }
}
