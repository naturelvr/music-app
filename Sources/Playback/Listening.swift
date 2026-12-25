import Foundation
import Observation

/// What was played, for Home's mixes, from the play log and the play history (0.44.0; Your listening has `Stats`).
/// The log is read off the main thread; the last result stays.
@MainActor
@Observable
final class Listening {
    struct Report: Equatable, Sendable {
        /// One row per song, newest first.
        var songs: [PlayedSong] = []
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

    func removeAll() { reports = [:] }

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
        let start = ListeningPeriod.month.start(now: now) ?? .distantPast
        let lately = all.filter { $0.at >= start }
        return [
            .month: Report(songs: joined(ListeningTotals.songs(in: lately, history: history), liked: liked)),
            .allTime: Report(songs: joined(everything, liked: liked)),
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
