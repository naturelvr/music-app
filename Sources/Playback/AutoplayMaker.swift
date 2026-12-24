import Foundation

/// Gets autoplay's songs (0.50.0): asks for the radios, lets `AutoplayRules` choose, and looks up songs that are only a
/// music video or a name. The choosing is done off the main thread. `Player` keeps what is between two choices.
enum AutoplayMaker {
    struct Ask: Sendable {
        /// The song autoplay started from.
        var first: Song?
        /// What the radios asked so far still have; the first one is that of `first`.
        var pools: [[Song]]
        /// In play order.
        var queue: [Song]
        /// Ids taken out with Clear.
        var dismissed: Set<String>
        var mutedArtists: Set<String>
        /// Heard to the end in this queue, newest first.
        var finished: [Song]
        /// Ids whose radio was asked for already.
        var asked: Set<String>
        var count: Int
    }

    struct Choice: Sendable {
        var song: Song
        let reason: String
    }

    // MARK: Radios

    /// The radio of a music video has only music videos, so the song itself is looked up and its radio is taken.
    static func firstRadio(_ id: String, of song: Song?, _ radio: any SongRadio) async throws -> (page: RadioPage, source: String, note: String?) {
        let page = try await radio.radio(for: id)
        let row = page.songs.first { $0.videoID == id }
        let isVideo = row?.isVideo ?? (page.songs.count(where: \.isVideo) * 2 > page.songs.count)
        guard isVideo, let video = row ?? song else { return (page, id, nil) }
        guard let itself = await SongLookup.shared.song(for: video), let better = try? await radio.radio(for: itself.videoID) else {
            return (page, id, "\(id) is a video, its song wasn't found")
        }
        return (better, itself.videoID, "\(id) is a video, the radio of its song \(itself.videoID) is used")
    }

    /// Up to two more songs whose radios are asked for.
    static func seeds(_ ask: Ask, _ known: AutoplayKnowledge) async -> [Song] {
        await Task.detached(priority: .userInitiated) {
            var songs: [String: Song] = [:]
            func mix(_ all: [Song]) -> [MixSong] {
                all.filter { !ask.asked.contains($0.videoID) && !$0.videoID.isEmpty }.map { song in
                    songs[song.videoID] = song
                    return MixSong(song)
                }
            }
            let radio = ask.pools.first ?? []
            // Also those the radio knows by their id, while an imported favourite is only a name.
            let inRadio = mix(radio).filter { known.taste.isFavourite($0.key) }
            var random = SystemRandomNumberGenerator()
            return AutoplayRules.seeds(first: ask.first.map { MixSong($0) }, radio: radio.map { MixSong($0) }, finished: mix(ask.finished),
                                       favourites: inRadio + mix(known.favourites), taste: known.taste, using: &random)
                .compactMap { songs[$0.id] }
        }.value
    }

    // MARK: Choosing

    /// The next songs, and what is left in the radios.
    static func choose(_ ask: Ask, _ known: AutoplayKnowledge) async -> (choices: [Choice], pools: [[Song]]) {
        let (choices, pools) = await Task.detached(priority: .userInitiated) { () -> ([Choice], [[Song]]) in
            let radios = ask.pools.map { pool in
                pool.filter { !ask.dismissed.contains($0.videoID) }.map { (mix: MixSong($0), song: $0) }
            }
            var inQueue = Set(ask.queue.map { MixSong($0).key })
            var random = SystemRandomNumberGenerator()
            let picks = AutoplayRules.picks(
                first: ask.first.map { MixSong($0) }, radios: radios.map { $0.map(\.mix) }, favourites: known.favourites.map { MixSong($0) },
                taste: known.taste, excluding: inQueue, muted: ask.mutedArtists,
                after: ask.queue.suffix(AutoplayRules.artistGap).map { SameSong.artistKey($0.artist) }, count: ask.count, using: &random)

            var songs = Dictionary(radios.joined().map { ($0.mix.id, $0.song) }, uniquingKeysWith: { first, _ in first })
            var named: [String: Song] = [:]
            for song in known.favourites {
                if song.videoID.isEmpty { named[MixSong(song).key] = song } else if songs[song.videoID] == nil { songs[song.videoID] = song }
            }
            let choices = picks.compactMap { pick in
                (songs[pick.song.id] ?? named[pick.song.key]).map { Choice(song: $0, reason: pick.reason) }
            }
            inQueue.formUnion(picks.map(\.song.key))
            return (choices, radios.map { $0.filter { !inQueue.contains($0.mix.key) }.map(\.song) })
        }.value
        return (await withSongs(choices, queue: ask.queue), pools)
    }

    /// The song instead of its music video, and the exact song for a name. A video without a song stays, a name without
    /// one is left out. Nothing twice.
    private static func withSongs(_ choices: [Choice], queue: [Song]) async -> [Choice] {
        let open = choices.indices.filter { choices[$0].song.isVideo || choices[$0].song.videoID.isEmpty }
        guard !open.isEmpty else { return choices }
        var found: [Int: Song] = [:]
        await withTaskGroup(of: (Int, Song?).self) { group in
            var rest = open[...]
            func next() {
                guard let place = rest.popFirst() else { return }
                let song = choices[place].song
                group.addTask { (place, await SongLookup.shared.song(for: song)) }
            }
            for _ in 0..<6 { next() }
            for await (place, song) in group {
                found[place] = song
                next()
            }
        }
        var ids = Set(queue.map(\.videoID))
        return choices.enumerated().compactMap { place, choice in
            var choice = choice
            if let song = found[place] { choice.song = song }
            return choice.song.videoID.isEmpty || !ids.insert(choice.song.videoID).inserted ? nil : choice
        }
    }
}

/// Finds the song that belongs to a music video or to a name (0.50.0), with Import's rules.
actor SongLookup {
    static let shared = SongLookup()

    enum Answer: Sendable {
        case found(Song)
        /// Looked for, there is none.
        case nothing
        /// No internet, or YouTube refused: may be found later.
        case failed
    }

    private var known: [String: Answer] = [:]
    private var nextTurn = ContinuousClock.now
    private var quietUntil = ContinuousClock.now

    /// Between two names, and after YouTube refused one: asking on would make it refuse everything else too.
    private static let gap = Duration.milliseconds(100)
    private static let rest = Duration.seconds(60)

    func song(for song: Song) async -> Song? {
        if case let .found(song) = await look(for: song) { return song }
        return nil
    }

    func look(for song: Song) async -> Answer {
        let name = song.videoID.isEmpty ? song.title + "\n" + song.artist : song.videoID
        if let answer = known[name] { return answer }
        let turn = max(nextTurn, .now)
        nextTurn = turn + Self.gap
        try? await Task.sleep(until: turn)
        if let answer = known[name] { return answer }
        guard !Task.isCancelled, quietUntil <= .now else { return .failed }
        do {
            let answer: Answer = try await Self.find(song).map { .found($0) } ?? .nothing
            known[name] = answer
            return answer
        } catch {
            if case .refused? = error as? SearchError { quietUntil = .now + Self.rest }
            return .failed
        }
    }

    private static func find(_ song: Song) async throws -> Song? {
        for wanted in ImportMatch.readings(title: song.title, artist: song.artist) {
            let judge = ImportMatch.Judge(wanted)
            var ranked: [ImportMatch.Ranked] = []
            for query in ImportMatch.queries(for: wanted) where !query.inVideos {
                let found = try await YTMusicSearch().filtered(query.text, inVideos: false)
                ranked += found.enumerated().compactMap { place, row in judge.ranked(ImportCandidate(row), place: place) }
                if let best = ImportMatch.choices(ranked, for: wanted).first(where: ImportMatch.isSongItself) {
                    return best.candidate.song
                }
            }
        }
        return nil
    }
}
