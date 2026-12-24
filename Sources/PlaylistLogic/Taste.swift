import Foundation

/// What Vela knows about a person's taste (0.50.0), worked out anew from the play log, the imported history and
/// the liked songs: nothing is saved. Pure, Foundation only: tested on Ubuntu.
///
/// Every play says something about its song and its artist. Finished and picked by hand says most, an early Next
/// speaks against it, a play that just stopped says nothing. The longer ago, the less it counts.
struct Taste: Equatable, Sendable {
    /// One play. `song` and `artist` are `SameSong` keys.
    struct Heard: Equatable, Sendable {
        let song: String
        let artist: String
        let at: Date
        /// Nil: the service doesn't say (YouTube's file).
        let seconds: Int?
        /// Next ended it.
        var byNext = false
        /// The person picked the song, autoplay didn't.
        var isPicked = false
    }

    struct Of: Equatable, Sendable {
        var score = 0.0
        /// Heard for at least 30 seconds.
        var plays = 0
        /// Early skips in a row, the newest ones.
        var skips = 0
        var last: Date?
    }

    private(set) var songs: [String: Of] = [:]
    private(set) var artists: [String: Double] = [:]

    /// A play counts from here on.
    static let countsFrom = 30
    /// After this many days a play counts half.
    static let halfDays = 90.0
    /// Skips older than this don't push a song out any more.
    static let skipDays = 180.0
    static let likedPoints = 3.0
    /// A song is a favourite from here on: liked, or heard about twice lately.
    static let favouriteFrom = 1.8

    init(_ plays: [Heard] = [], liked: Set<String> = [], artistOf: [String: String] = [:], now: Date = Date()) {
        var owner = artistOf
        for play in plays.sorted(by: { $0.at < $1.at }) {
            owner[play.song] = play.artist
            var song = songs[play.song] ?? Of()
            let days = max(now.timeIntervalSince(play.at) / 86_400, 0)
            if Self.isEarlySkip(play) {
                // The second in a row counts twice, the third three times.
                song.skips = days <= Self.skipDays ? song.skips + 1 : 0
                song.score -= Double(max(song.skips, 1)) * Self.fade(days)
            } else {
                song.score += Self.points(play) * Self.fade(days)
                if play.seconds.map({ $0 >= Self.countsFrom }) ?? true {
                    song.plays += 1
                    song.skips = 0
                }
            }
            song.last = play.at
            songs[play.song] = song
        }
        for key in liked { songs[key, default: Of()].score += Self.likedPoints }
        for (key, song) in songs {
            guard let artist = owner[key], !artist.isEmpty else { continue }
            // One song on repeat isn't the whole artist.
            artists[artist, default: 0] += min(max(song.score, -2), 4)
        }
    }

    /// 1 today, a half after 90 days, a fifth after a year.
    static func fade(_ days: Double) -> Double { 1 / (1 + days / halfDays) }

    static func isEarlySkip(_ play: Heard) -> Bool {
        play.byNext && (play.seconds ?? countsFrom) < countsFrom
    }

    private static func points(_ play: Heard) -> Double {
        guard let seconds = play.seconds else { return 0.7 }
        if seconds < countsFrom { return 0 }
        // Next after a while: had enough of it, not more.
        if play.byNext { return seconds < 60 ? -0.2 : 0.4 }
        return play.isPicked ? 1.2 : 1
    }

    func song(_ key: String) -> Of { songs[key] ?? Of() }

    /// Three early skips in a row, or many: autoplay leaves it out.
    func isOut(_ key: String) -> Bool {
        guard let song = songs[key] else { return false }
        return song.skips >= 3 || song.score <= -3
    }

    func isArtistOut(_ artist: String) -> Bool { artists[artist, default: 0] <= -5 }

    func isFavourite(_ key: String) -> Bool { song(key).score >= Self.favouriteFrom && !isOut(key) }

    /// Between -1 and 1.
    func liking(song key: String) -> Double { Self.even(song(key).score, 3) }
    func liking(artist: String) -> Double { Self.even(artists[artist, default: 0], 6) }

    private static func even(_ score: Double, _ half: Double) -> Double { score / (abs(score) + half) }
}

/// Did it get better? How many of autoplay's songs were skipped early, week by week (debug report).
struct AutoplayWeek: Equatable, Sendable {
    let start: Date
    var plays = 0
    var skipped = 0

    var percent: Int { plays == 0 ? 0 : Int((Double(skipped) / Double(plays) * 100).rounded()) }

    /// Newest first. `plays`: those autoplay chose.
    static func weeks(_ plays: [Taste.Heard], calendar: Calendar = .current, limit: Int = 8) -> [AutoplayWeek] {
        var weeks: [Date: AutoplayWeek] = [:]
        for play in plays where !play.isPicked {
            // A song that only stopped at once wasn't heard.
            guard Taste.isEarlySkip(play) || (play.seconds ?? 0) >= Taste.countsFrom,
                  let start = calendar.dateInterval(of: .weekOfYear, for: play.at)?.start else { continue }
            weeks[start, default: AutoplayWeek(start: start)].plays += 1
            if Taste.isEarlySkip(play) { weeks[start]?.skipped += 1 }
        }
        return Array(weeks.values.sorted { $0.start > $1.start }.prefix(limit))
    }
}
