import Foundation

/// What Settings > Your listening counts (0.44.0).
enum ListeningPeriod: String, CaseIterable, Hashable, Sendable {
    case month
    case allTime

    /// "Last 30 days", not the calendar month: that would be empty on every 1st (Nikola, 23 Dec).
    static let days = 30

    /// When the period begins; nil: at the first play.
    func start(now: Date) -> Date? {
        self == .month ? now.addingTimeInterval(-Double(Self.days) * 24 * 60 * 60) : nil
    }
}

/// One song with its plays in a period.
struct PlayedSong: Equatable, Sendable {
    let videoID: String
    var title: String
    var artist: String
    var artistID: String?
    var album: String?
    var duration: String?
    var artworkURL: URL?
    var plays: Int
    var lastPlayed: Date
}

/// Counts the play log and the play history together. The log has every play since 0.23.0 with the
/// seconds heard; the history has the counts from before it, for its newest 500 songs. Pure,
/// Foundation only: tested on Ubuntu.
enum ListeningTotals {
    /// A line of the log that is a play, with the time heard.
    struct Play: Equatable, Sendable {
        let videoID: String
        let title: String
        let artist: String
        let artistID: String?
        let album: String?
        let artworkURL: URL?
        let at: Date
        var seconds: Int
        /// `autoplay` or `picked`; nil before 0.47.0.
        var source: String?
        /// Next ended it.
        var byNext = false
        var albumID: String?
    }

    /// Any line of the log: a play or its time.
    private struct Line: Decodable {
        let play: UUID?
        let videoID: String?
        let title: String?
        let artist: String?
        let artistID: String?
        let album: String?
        let albumID: String?
        let artworkURL: URL?
        let at: Date?
        let heard: UUID?
        let seconds: Int?
        let source: String?
        let next: Bool?
    }

    /// The log's plays in its order. Lines that can't be read (cut off by a crash) are skipped, and
    /// a play that is there twice counts once.
    static func plays(in log: String) -> [Play] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var plays: [Play] = []
        var places: [UUID: Int] = [:]
        var heard: [UUID: Int] = [:]
        var nexts: Set<UUID> = []
        for text in log.split(separator: "\n") {
            guard let line = try? decoder.decode(Line.self, from: Data(text.utf8)) else { continue }
            if let id = line.heard, let seconds = line.seconds {
                // Each line has the total so far.
                heard[id] = max(heard[id] ?? 0, seconds)
                if line.next == true { nexts.insert(id) }
            } else if let id = line.play, places[id] == nil, let videoID = line.videoID, let title = line.title,
                      let artist = line.artist, let at = line.at {
                places[id] = plays.count
                plays.append(Play(videoID: videoID, title: title, artist: artist, artistID: line.artistID,
                                  album: line.album, artworkURL: line.artworkURL, at: at, seconds: 0, source: line.source, albumID: line.albumID))
            }
        }
        for (id, seconds) in heard {
            if let place = places[id] { plays[place].seconds = seconds }
        }
        for id in nexts {
            if let place = places[id] { plays[place].byNext = true }
        }
        return plays
    }

    /// Whole minutes heard.
    static func minutes(_ plays: [Play]) -> Int {
        plays.reduce(0) { $0 + max($1.seconds, 0) } / 60
    }

    /// One per video id, newest first. The history knows the covers and lengths.
    static func songs(in plays: [Play], history: [PlayedSong]) -> [PlayedSong] {
        let known = Dictionary(history.map { ($0.videoID, $0) }, uniquingKeysWith: { first, _ in first })
        var songs: [String: PlayedSong] = [:]
        for play in plays.sorted(by: { $0.at < $1.at }) {
            let before = songs[play.videoID]
            let entry = known[play.videoID]
            songs[play.videoID] = PlayedSong(
                videoID: play.videoID, title: play.title, artist: play.artist,
                artistID: play.artistID ?? before?.artistID,
                album: play.album ?? before?.album ?? entry?.album,
                duration: entry?.duration,
                artworkURL: entry?.artworkURL ?? play.artworkURL ?? before?.artworkURL,
                plays: (before?.plays ?? 0) + 1, lastPlayed: play.at
            )
        }
        return songs.values.sorted { $0.lastPlayed > $1.lastPlayed }
    }

    /// All time: a song's higher count of the two (the history also counted what the log has).
    static func allTime(logged: [PlayedSong], history: [PlayedSong]) -> [PlayedSong] {
        var songs = Dictionary(logged.map { ($0.videoID, $0) }, uniquingKeysWith: { first, _ in first })
        for entry in history {
            guard var song = songs[entry.videoID] else {
                songs[entry.videoID] = entry
                continue
            }
            song.plays = max(song.plays, entry.plays)
            song.lastPlayed = max(song.lastPlayed, entry.lastPlayed)
            songs[entry.videoID] = song
        }
        return songs.values.sorted { $0.lastPlayed > $1.lastPlayed }
    }

    /// Copies of one song (album, single, clean version) as one.
    static func joined(_ copies: [PlayedSong], shown: PlayedSong) -> PlayedSong {
        var song = shown
        song.plays = copies.reduce(0) { $0 + $1.plays }
        song.lastPlayed = copies.map(\.lastPlayed).max() ?? shown.lastPlayed
        song.artistID = shown.artistID ?? copies.lazy.compactMap(\.artistID).first
        return song
    }
}
