import Foundation
import Testing
@testable import PlaylistLogic

@Suite("Your listening: the play log and the history together")
struct ListeningTotalsTests {
    private let one = "11111111-1111-1111-1111-111111111111"
    private let two = "22222222-2222-2222-2222-222222222222"
    private let three = "33333333-3333-3333-3333-333333333333"

    private func play(_ id: String, _ video: String, at: String, more: String = "") -> String {
        #"{"videoID":"\#(video)","play":"\#(id)","title":"Title \#(video)","artist":"Artist","at":"\#(at)"\#(more)}"#
    }
    private func heard(_ id: String, _ seconds: Int) -> String { #"{"seconds":\#(seconds),"heard":"\#(id)"}"# }
    private func date(_ text: String) throws -> Date { try Date(text, strategy: .iso8601) }
    private func song(_ id: String, plays: Int, at: TimeInterval, artistID: String? = nil, cover: String? = nil) -> PlayedSong {
        PlayedSong(videoID: id, title: id, artist: "A", artistID: artistID, artworkURL: cover.flatMap { URL(string: $0) },
                   plays: plays, lastPlayed: Date(timeIntervalSince1970: at))
    }

    @Test("A play's last time counts, whatever the order of a line's keys")
    func readsPlays() throws {
        let log = [play(one, "a", at: "2026-12-21T10:00:00Z", more: #","artistID":"UC1","album":"Live","artworkURL":"https://x.y/c.jpg""#),
                   heard(one, 40), heard(one, 95), play(two, "b", at: "2026-12-22T10:00:00Z"), heard(two, 30)].joined(separator: "\n")
        let plays = ListeningTotals.plays(in: log)
        #expect(plays.map(\.videoID) == ["a", "b"])
        #expect(plays.map(\.seconds) == [95, 30])
        #expect(plays[0].artistID == "UC1")
        #expect(plays[0].album == "Live")
        #expect(plays[0].artworkURL?.absoluteString == "https://x.y/c.jpg")
        #expect(try plays[0].at == date("2026-12-21T10:00:00Z"))
        #expect(ListeningTotals.minutes(plays) == 2)
    }

    @Test("What autoplay notes since 0.47.0 changes nothing here")
    func autoplayNotes() {
        let log = [play(one, "a", at: "2026-12-24T10:00:00Z", more: #","source":"autoplay""#),
                   #"{"heard":"\#(one)","seconds":61,"next":true}"#].joined(separator: "\n")
        #expect(ListeningTotals.plays(in: log).map(\.seconds) == [61])
    }

    @Test("Broken lines, a play that is there twice and time without a play are skipped")
    func skipsBadLines() {
        let log = [play(one, "a", at: "2026-12-21T10:00:00Z"), play(one, "a", at: "2026-12-21T10:00:00Z"),
                   #"{"play":"222"#, "", heard(three, 500), "not json", heard(one, 60)].joined(separator: "\n") + "\n"
        let plays = ListeningTotals.plays(in: log)
        #expect(plays.count == 1)
        #expect(ListeningTotals.minutes(plays) == 1)
        #expect(ListeningTotals.plays(in: "").isEmpty)
    }

    @Test("One row per song, newest first, with the history's cover and length")
    func songsInAPeriod() {
        let log = [play(one, "a", at: "2026-12-21T10:00:00Z"), play(two, "b", at: "2026-12-21T11:00:00Z"),
                   play(three, "a", at: "2026-12-22T10:00:00Z")].joined(separator: "\n")
        var known = song("a", plays: 9, at: 0, cover: "https://x.y/a.jpg")
        known.duration = "3:20"
        let songs = ListeningTotals.songs(in: ListeningTotals.plays(in: log), history: [known])
        #expect(songs.map(\.videoID) == ["a", "b"])
        #expect(songs.map(\.plays) == [2, 1])
        #expect(songs[0].duration == "3:20")
        #expect(songs[0].artworkURL?.absoluteString == "https://x.y/a.jpg")
    }

    @Test("All time takes a song's higher count and keeps songs that only one of them knows")
    func allTime() {
        let all = ListeningTotals.allTime(
            logged: [song("a", plays: 2, at: 50, artistID: "UC1"), song("gone", plays: 3, at: 40), song("more", plays: 7, at: 30)],
            history: [song("a", plays: 9, at: 50), song("old", plays: 4, at: 10), song("more", plays: 5, at: 30)])
        #expect(all.map(\.videoID) == ["a", "gone", "more", "old"])
        #expect(all.map(\.plays) == [9, 3, 7, 4])
        #expect(all[0].artistID == "UC1")
    }

    @Test("Copies of a song are one row")
    func copies() {
        let shown = song("single", plays: 4, at: 10)
        let joined = ListeningTotals.joined([shown, song("album", plays: 9, at: 90, artistID: "UC1")], shown: shown)
        #expect(joined.videoID == "single")
        #expect(joined.plays == 13)
        #expect(joined.lastPlayed == Date(timeIntervalSince1970: 90))
        #expect(joined.artistID == "UC1")
    }

    @Test("Last 30 days, not the calendar month")
    func period() throws {
        let now = try date("2027-01-01T08:00:00Z")
        #expect(try ListeningPeriod.month.start(now: now) == date("2026-12-02T08:00:00Z"))
        #expect(ListeningPeriod.allTime.start(now: now) == nil)
    }

    /// Since 0.47.0 the log says who chose a song and whether Next ended it.
    @Test func whoChoseItAndHowItEnded() {
        let id = UUID().uuidString, other = UUID().uuidString
        let log = """
        {"play":"\(id)","videoID":"a","title":"A","artist":"X","at":"2026-12-24T10:00:00Z","source":"autoplay"}
        {"heard":"\(id)","seconds":4,"next":true}
        {"heard":"\(id)","seconds":4}
        {"play":"\(other)","videoID":"b","title":"B","artist":"X","at":"2026-12-24T10:01:00Z"}
        {"heard":"\(other)","seconds":90}
        """
        let plays = ListeningTotals.plays(in: log)
        #expect(plays.map(\.byNext) == [true, false])
        #expect(plays.map(\.source) == ["autoplay", nil])
        #expect(plays.map(\.seconds) == [4, 90])
    }
}
