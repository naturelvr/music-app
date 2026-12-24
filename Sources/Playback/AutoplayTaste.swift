import Foundation

/// What autoplay knows when it chooses (0.50.0).
struct AutoplayKnowledge: Sendable {
    var taste = Taste()
    /// Best first. An imported one can be known by its name only: its `videoID` is empty.
    var favourites: [Song] = []
    /// How many of autoplay's songs were skipped early, newest week first.
    var weeks: [AutoplayWeek] = []
}

/// The person's taste for autoplay (0.50.0): from the play log, the liked songs and the imported history. All of it
/// stays on the phone, and nothing new is saved. Worked out off the main thread, when autoplay chooses songs.
@MainActor
final class AutoplayTaste {
    private let history: PlayHistory
    private let likes: LikedSongs
    private let imported: () -> ImportedHistoryStore
    private(set) var known = AutoplayKnowledge()
    private var made: (at: Date, likes: Int)?
    private var task: Task<AutoplayKnowledge, Never>?

    /// Worked out again after this many seconds.
    private static let goodFor: TimeInterval = 5 * 60
    nonisolated private static let mostFavourites = 1500

    init(history: PlayHistory, likes: LikedSongs, imported: @escaping () -> ImportedHistoryStore) {
        self.history = history
        self.likes = likes
        self.imported = imported
    }

    func current() async -> AutoplayKnowledge {
        if let made, Date().timeIntervalSince(made.at) < Self.goodFor, made.likes == likes.entries.count { return known }
        if let task { return await task.value }
        let task = Task { await learn() }
        self.task = task
        known = await task.value
        made = (Date(), likes.entries.count)
        self.task = nil
        return known
    }

    private func learn() async -> AutoplayKnowledge {
        let log = await history.log.text()
        let other = await imported().contentsLater()
        let played = history.entries, liked = likes.songs
        return await Task.detached(priority: .userInitiated) {
            Self.learn(log: ListeningTotals.plays(in: log), history: played, liked: liked, imported: other)
        }.value
    }

    nonisolated private static func learn(log: [ListeningTotals.Play], history: [PlayHistory.Entry], liked: [Song],
                                          imported: ImportedHistory?) -> AutoplayKnowledge {
        /// By key: the liked copy first, then the one played last, then only a name.
        var songs: [String: Song] = [:]
        var artistOf: [String: String] = [:]
        func keep(_ song: Song) -> (song: String, artist: String) {
            let of = MixSong(song)
            if songs[of.key].map(\.videoID.isEmpty) ?? true { songs[of.key] = song }
            artistOf[of.key] = of.artistKey
            return (of.key, of.artistKey)
        }

        let likedKeys = Set(liked.map { keep($0).song })
        var heard: [Taste.Heard] = []
        var byAutoplay: [Taste.Heard] = []

        // Vela's own log, newest first so that the copy played last is kept.
        var keys: [String: (song: String, artist: String)] = [:]
        var logged: [String: Int] = [:]
        for play in log.reversed() {
            logged[play.videoID, default: 0] += 1
            let key = keys[play.videoID] ?? keep(Song(videoID: play.videoID, title: play.title, artist: play.artist, album: play.album,
                                                      duration: nil, artworkURL: play.artworkURL))
            keys[play.videoID] = key
            let one = Taste.Heard(song: key.song, artist: key.artist, at: play.at, seconds: play.seconds, byNext: play.byNext,
                                  isPicked: play.source == "picked")
            heard.append(one)
            if play.source == "autoplay" { byAutoplay.append(one) }
        }
        // Plays from before the log: how many, but not how long.
        for entry in history {
            let more = entry.playCount - logged[entry.videoID, default: 0]
            guard more > 0 else { continue }
            let key = keep(entry.song)
            for _ in 0..<min(more, 5) {
                heard.append(Taste.Heard(song: key.song, artist: key.artist, at: entry.lastPlayed, seconds: nil))
            }
        }
        for service in imported?.services ?? [] {
            guard let plays = imported?[service] else { continue }
            let names = plays.songs.map { song in
                keep(Song(videoID: "", title: song.title, artist: song.artist, album: song.album, duration: nil, artworkURL: nil))
            }
            for play in plays.plays {
                heard.append(Taste.Heard(song: names[play.song].song, artist: names[play.song].artist,
                                         at: Date(timeIntervalSince1970: Double(play.start)), seconds: play.seconds,
                                         byNext: play.end == .skipped))
            }
        }

        let taste = Taste(heard, liked: likedKeys, artistOf: artistOf)
        let favourites = songs.filter { taste.isFavourite($0.key) }
            .sorted { (taste.song($0.key).score, $0.key) > (taste.song($1.key).score, $1.key) }
            .prefix(mostFavourites).map(\.value)
        return AutoplayKnowledge(taste: taste, favourites: favourites, weeks: AutoplayWeek.weeks(byAutoplay))
    }

    /// Debug report: did it get better?
    func weekLines() async -> [String] {
        let known = await current()
        guard !known.weeks.isEmpty else { return ["none of autoplay's songs played yet"] }
        return known.weeks.map { week in
            "week of \(week.start.formatted(date: .abbreviated, time: .omitted)): \(week.skipped) of \(week.plays) skipped early (\(week.percent)%)"
        }
    }
}
