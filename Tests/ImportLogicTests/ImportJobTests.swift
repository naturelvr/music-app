import Foundation
import Testing
@testable import ImportLogic

private func song(_ title: String) -> ImportSong { ImportSong(title: title, artist: "A", seconds: 200) }

private func choice(_ id: String, sure: Bool = true) -> ImportChoice {
    ImportChoice(candidate: ImportCandidate(videoID: id, title: id, artist: "A", duration: "3:20"),
                 doubt: sure ? nil : ImportDoubt(version: "live"))
}

@Suite("Import: a running import")
struct ImportJobTests {
    private func job() -> ImportJob {
        ImportJob(service: .spotify, isFromFile: true, playlists: [
            ServicePlaylist(name: "One", songs: [song("a"), song("b"), song("a"), song("c")], addedAt: [Date(timeIntervalSince1970: 1), nil, nil, nil]),
            ServicePlaylist(name: "Two", songs: [song("c"), song("d")]),
        ], liked: ServicePlaylist(name: "", songs: [song("d"), song("e")]))
    }

    @Test func eachSongIsLookedUpOnce() {
        let job = job()
        #expect(job.songs.map(\.title) == ["a", "b", "c", "d", "e"])
        #expect(job.lists.map(\.songs) == [[0, 1, 2], [2, 3], [3, 4]])
        #expect(job.lists.map(\.isLiked) == [false, false, true])
        #expect(job.lists[0].addedAt == [Date(timeIntervalSince1970: 1), nil, nil])
        #expect(job.waiting(3, except: [0]) == [1, 2, 3])
        #expect(job.stage == .finding && job.name == "Spotify")
        #expect(ImportJob(service: .apple, isFromFile: true, playlists: []).stage == .ready)
    }

    @Test func answersAndPicks() throws {
        var job = job()
        job.answer(0, with: [choice("v0")])
        job.answer(1, with: [choice("v1", sure: false), choice("v2", sure: false)])
        job.answer(2, with: [])
        job.answer(3, with: [choice("v0")])
        #expect(job.stage == .finding && job.done == 4)
        #expect(job.doneCount(in: job.lists[0]) == 3)
        job.answer(4, with: [choice("v4")])
        job.answer(9, with: [])
        #expect(job.stage == .ready)
        #expect(job.found == [0, 3, 4] && job.toCheck == [1] && job.missing == [2])
        #expect(job.songsToAdd == 2)
        #expect(job.listNames(of: 2) == ["One", "Two"] && job.listNames(of: 4).isEmpty)
        job.pick("v2", at: 1)
        #expect(job.toCheck.isEmpty && job.foundCount(in: job.lists[0]) == 2)
        #expect(job.songs(for: job.lists[0]).map(\.song.videoID) == ["v0", "v2"])
        job.pick(nil, at: 1)
        #expect(job.missing == [1, 2] && job.songs(for: job.lists[0]).map(\.song.videoID) == ["v0"])
        // The state survives being saved.
        let copy = try JSONDecoder().decode(ImportJob.self, from: JSONEncoder().encode(job))
        #expect(copy == job)
    }

    @Test func laterPicksGoWhereTheyBelong() {
        let order = ["a", "b", "c", "d"]
        #expect(ImportJob.merged(["b"], order: order, into: ["a", "c", "d"]) == ["a", "b", "c", "d"])
        #expect(ImportJob.merged(["a"], order: order, into: ["c", "d"]) == ["a", "c", "d"])
        // The playlist was changed in Vela in the meantime.
        #expect(ImportJob.merged(["b", "d"], order: order, into: ["x", "c", "a", "y"]) == ["x", "c", "d", "a", "b", "y"])
        #expect(ImportJob.merged(["a"], order: order, into: ["a", "x"]) == ["a", "x"])
        #expect(ImportJob.merged(["b", "a"], order: order, into: []) == ["a", "b"])
    }

    @Test func timeLeft() {
        #expect(ImportJob.minutesLeft(done: 4, of: 100, after: 10) == nil)
        #expect(ImportJob.minutesLeft(done: 100, of: 700, after: 60) == 6)
        #expect(ImportJob.minutesLeft(done: 100, of: 101, after: 60) == 1)
        #expect(ImportJob.minutesLeft(done: 100, of: 100, after: 60) == nil)
    }
}

@Suite("Import: history from other services")
struct ImportedPlaysTests {
    private func plays(_ starts: [Int], seconds: Int? = 100, title: String = "a") -> ImportedPlays {
        var plays = ImportedPlays()
        for start in starts { plays.add(.init(title: title, artist: "A"), start: start, seconds: seconds, end: .unknown) }
        return plays
    }

    @Test func importingTwiceChangesNothing() throws {
        var history = ImportedHistory()
        #expect(history.isEmpty && history.services.isEmpty)
        #expect(history.add(plays([1001, 5001]), from: .spotify) == 2)
        #expect(history.add(plays([1001, 5001]), from: .spotify) == 0)
        #expect(history.add(plays([5001, 9001]), from: .spotify) == 1)
        #expect(history.add(plays([7], seconds: nil), from: .youtube) == 1)
        #expect(history.services == [.spotify, .youtube])
        #expect(history[.spotify]?.plays.map(\.start) == [1001, 5001, 9001])
        #expect(history[.spotify]?.span == Date(timeIntervalSince1970: 1001)...Date(timeIntervalSince1970: 9001))
        let copy = try JSONDecoder().decode(ImportedHistory.self, from: JSONEncoder().encode(history))
        #expect(copy == history)
        var other = ImportedHistory()
        other.addMissing(copy)
        #expect(other == history)
        history.remove(.spotify)
        #expect(history.services == [.youtube])
    }

    @Test func damagedPlaysAreRefused() {
        let bad = Data(#"{"songs":[],"numbers":"AAAAAAEAAAACAAAAAwAAAA=="}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(ImportedPlays.self, from: bad) }
    }

    @Test func aHundredThousandPlaysStaySmall() throws {
        var plays = ImportedPlays()
        for i in 0..<100_000 { plays.add(.init(title: "Song \(i % 3000)", artist: "Artist \(i % 700)"), start: 1_600_000_000 + i * 240, seconds: 200, end: .finished) }
        let tidy = plays.withoutRepeats()
        #expect(tidy.count == 100_000)
        #expect(try JSONEncoder().encode(tidy).count < 4_000_000)
    }

    /// What can still be chosen, before and after adding.
    @Test func choosingAgain() {
        var job = ImportJob(service: .spotify, isFromFile: false, playlists: [ServicePlaylist(name: "A", songs: (0..<3).map {
            ImportSong(title: "Song \($0)", artist: "Somebody", seconds: 200)
        })])
        func choice(_ id: String, _ doubt: ImportDoubt?) -> ImportChoice {
            ImportChoice(candidate: ImportCandidate(videoID: id, title: id, artist: "Somebody", artworkURL: "cover-" + id), doubt: doubt)
        }
        job.answer(0, with: [choice("sure", nil)])
        #expect(!job.canPick(1))
        job.answer(1, with: [choice("a", ImportDoubt(secondsOff: 20)), choice("b", ImportDoubt(secondsOff: 30))])
        #expect(!job.canPick(1), "not while songs are being found")
        job.answer(2, with: [])
        #expect(job.stage == .ready)
        #expect([0, 1, 2].map(job.canPick) == [false, true, false])
        #expect(job.covers(of: job.lists[0]) == ["cover-sure"])

        job.pick("b", at: 1)
        #expect(job.canPick(1) && job.covers(of: job.lists[0]) == ["cover-sure", "cover-b"])
        job.pick(nil, at: 1)
        #expect(job.canPick(1) && job.missing == [1, 2])
        job.stage = .added
        #expect(job.canPick(1) && job.isFinished)
        job.pick("a", at: 1)
        #expect(!job.canPick(1), "it is in the playlist now")
    }

    @Test func theSameLinkAgain() {
        let list = ServicePlaylist(name: "A", songs: [ImportSong(title: "One", artist: "Somebody"), ImportSong(title: "Two", artist: "Somebody")])
        var job = ImportJob(service: .apple, isFromFile: false, playlists: [list])
        #expect(job.isFromLink(of: .apple, list))
        #expect(!job.isFromLink(of: .spotify, list))
        #expect(!job.isFromLink(of: .apple, ServicePlaylist(name: "A", songs: Array(list.songs.prefix(1)))))
        job.stage = .added
        #expect(!job.isFromLink(of: .apple, list))
    }
}
