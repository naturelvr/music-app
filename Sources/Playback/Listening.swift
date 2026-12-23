import Foundation
import Observation

/// The numbers of Settings > Your listening (0.44.0), from the play log and the play history.
/// The log is read off the main thread; the last result stays, so the page opens with it.
@MainActor
@Observable
final class Listening {
    struct Report: Equatable, Sendable {
        /// One row per song, newest first.
        var songs: [PlayedSong] = []
        var minutes = 0
        /// The log's first day, if older plays are missing from this period's numbers.
        var countedSince: Date?

        var plays: Int { songs.reduce(0) { $0 + $1.plays } }
        var stats: [ListeningStats.Song] {
            songs.map { ListeningStats.Song(id: $0.videoID, artist: $0.artist, playCount: $0.plays, lastPlayed: $0.lastPlayed) }
        }
    }

    private(set) var reports: [ListeningPeriod: Report] = [:]

    func refresh(_ history: PlayHistory, likes: LikedSongs) async {
        let log = await history.log.text()
        let played = history.entries.map { PlayedSong($0) }
        let liked = Set(likes.entries.map(\.videoID))
        let made = await Task.detached(priority: .userInitiated) {
            Self.reports(history: played, log: log, liked: liked, now: Date())
        }.value
        if made != reports { reports = made }
    }

    /// Until the log is read: from the history alone.
    func report(_ period: ListeningPeriod, _ history: PlayHistory, likes: LikedSongs) -> Report {
        if let report = reports[period] { return report }
        let made = Self.reports(history: history.entries.map { PlayedSong($0) }, log: "",
                                liked: Set(likes.entries.map(\.videoID)), now: Date())
        return made[period] ?? Report()
    }

    nonisolated private static func reports(history: [PlayedSong], log: String, liked: Set<String>,
                                            now: Date) -> [ListeningPeriod: Report] {
        let all = ListeningTotals.plays(in: log)
        let everything = ListeningTotals.allTime(logged: ListeningTotals.songs(in: all, history: history), history: history)
        // Plays from before the log have no time and no date of their own.
        let firstDay = everything.reduce(0) { $0 + $1.plays } > all.count ? all.map(\.at).min() : nil

        let start = ListeningPeriod.month.start(now: now) ?? .distantPast
        let lately = all.filter { $0.at >= start }
        return [
            .month: Report(songs: joined(ListeningTotals.songs(in: lately, history: history), liked: liked),
                           minutes: ListeningTotals.minutes(lately),
                           countedSince: firstDay.flatMap { $0 > start ? $0 : nil }),
            .allTime: Report(songs: joined(everything, liked: liked), minutes: ListeningTotals.minutes(all),
                             countedSince: firstDay),
        ]
    }

    /// Copies of a song as one row, as on Home.
    nonisolated private static func joined(_ songs: [PlayedSong], liked: Set<String>) -> [PlayedSong] {
        SameSong.groups(songs, key: { SameSong.key(title: $0.title, artist: $0.artist, album: $0.album) },
                        isLiked: { liked.contains($0.videoID) })
            .map { ListeningTotals.joined($0.copies, shown: $0.shown) }
            .sorted { $0.lastPlayed > $1.lastPlayed }
    }
}

extension PlayedSong {
    init(_ entry: PlayHistory.Entry) {
        self.init(videoID: entry.videoID, title: entry.title, artist: entry.artist, album: entry.album,
                  duration: entry.duration, artworkURL: entry.artworkURL, plays: entry.playCount, lastPlayed: entry.lastPlayed)
    }

    var song: Song {
        Song(videoID: videoID, title: title, artist: artist, album: album, duration: duration, artworkURL: artworkURL)
    }
}
