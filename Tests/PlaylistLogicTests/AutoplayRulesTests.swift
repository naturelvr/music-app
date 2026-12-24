import Foundation
import Testing
@testable import PlaylistLogic

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }
private func heard(_ song: String, by artist: String = "a", _ days: Double = 1, seconds: Int? = 200, next: Bool = false, picked: Bool = false) -> Taste.Heard {
    Taste.Heard(song: song, artist: artist, at: ago(days), seconds: seconds, byNext: next, isPicked: picked)
}
private func song(_ name: String, by artist: String, isVideo: Bool = false) -> MixSong {
    MixSong(id: "id-" + name, title: name, key: name, artistKey: artist, isVideo: isVideo)
}

@Suite struct TasteTests {
    @Test func whatAPlaySays() {
        let taste = Taste([
            heard("finished"), heard("picked", picked: true), heard("skipped", seconds: 8, next: true),
            heard("stopped", seconds: 8), heard("unknown", seconds: nil), heard("later", seconds: 150, next: true),
        ], now: now)
        func score(_ key: String) -> Double { taste.song(key).score }
        #expect(score("picked") > score("finished"))
        #expect(score("finished") > score("unknown"))
        #expect(score("unknown") > score("later"))
        #expect(score("later") > 0)
        #expect(score("stopped") == 0 && taste.song("stopped").plays == 0)
        #expect(score("skipped") < 0 && score("skipped") > -1.1)
    }

    @Test func oneSkipIsLittleThreeInARowAreTooMany() {
        let one = Taste([heard("s", 3), heard("s", 2), heard("s", 1, seconds: 5, next: true)], now: now)
        #expect(!one.isOut("s") && one.song("s").score > 0)
        let three = Taste([heard("s", 9), heard("s", 8), heard("s", 7), heard("s", 6), heard("s", 5)]
            + (1...3).map { heard("s", Double($0), seconds: 5, next: true) }, now: now)
        #expect(three.isOut("s"))
        // Heard to the end again: back in.
        let again = Taste((2...4).map { heard("s", Double($0), seconds: 5, next: true) } + (0..<6).map { _ in heard("s", 1, picked: true) }, now: now)
        #expect(!again.isOut("s"))
        // Long ago: forgotten.
        #expect(!Taste((1...3).map { heard("s", 400 + Double($0), seconds: 5, next: true) }, now: now).isOut("s"))
    }

    @Test func oldPlaysFade() {
        #expect(Taste.fade(0) == 1)
        #expect(Taste.fade(90) == 0.5)
        let taste = Taste([heard("new", 2), heard("old", 900)], now: now)
        #expect(taste.song("new").score > 5 * taste.song("old").score)
    }

    @Test func likedCountsAndOneSongIsNotTheArtist() {
        let taste = Taste((0..<50).map { _ in heard("loop", by: "one") } + (0..<6).map { heard("s\($0)", by: "many", picked: true) },
                          liked: ["heart"], artistOf: ["heart": "liked"], now: now)
        #expect(taste.isFavourite("heart") && taste.isFavourite("loop"))
        #expect(taste.artists["one"]! == 4)
        #expect(taste.artists["many"]! > 4)
        #expect(taste.artists["liked"]! == 3)
        #expect(taste.liking(song: "loop") < 1 && taste.liking(artist: "nobody") == 0)
    }

    @Test func skipsByWeek() {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .gmt
        let weeks = AutoplayWeek.weeks([
            heard("a", 1), heard("b", 1, seconds: 4, next: true), heard("c", 1, seconds: 4), heard("d", 1, picked: true),
            heard("e", 15, seconds: 3, next: true),
        ], calendar: calendar)
        #expect(weeks.map(\.percent) == [50, 100])
        #expect(weeks.map(\.plays) == [2, 1])
    }
}

@Suite struct AutoplayRulesTests {
    private func radio(_ prefix: String, _ count: Int = 50, artists: Int = 25) -> [MixSong] {
        (0..<count).map { song("\(prefix)\($0)", by: "\(prefix)-artist\($0 % artists)") }
    }
    private func picks(first: MixSong? = song("seed", by: "seed"), _ radios: [[MixSong]], favourites: [MixSong] = [], taste: Taste = Taste(),
                       excluding: Set<String> = [], muted: Set<String> = [], count: Int = 24, seed: UInt64 = 1) -> [AutoplayRules.Pick] {
        var rng = Steps(state: seed)
        return AutoplayRules.picks(first: first, radios: radios, favourites: favourites, taste: taste, excluding: excluding,
                                   muted: muted, count: count, now: now, using: &rng)
    }

    @Test func aThirdAreFavourites() {
        let list = radio("r")
        let loved = list.enumerated().filter { $0.offset % 3 == 0 }.map(\.element)
        let taste = Taste(loved.flatMap { s in [heard(s.key, by: s.artistKey, 3), heard(s.key, by: s.artistKey, 2)] }, now: now)
        let made = picks([list], taste: taste)
        #expect(made.count == 24)
        #expect(made.count(where: \.isFavourite) == 8)
        #expect(made.enumerated().allSatisfy { $0.element.isFavourite == ($0.offset % 3 == 2) })
        #expect(Set(made.map(\.song.key)).count == 24)
    }

    @Test func nothingKnownIsYouTubesOrderMoreOrLess() {
        let list = radio("r")
        let made = picks([list])
        #expect(made.count == 24 && made.allSatisfy { !$0.isFavourite })
        // The first half of the radio, not its end.
        let places = made.map { pick in list.firstIndex { $0.key == pick.song.key }! }
        #expect(places.reduce(0, +) / places.count < 18)
    }

    @Test func songsInMoreRadiosComeFirst() {
        let both = (0..<5).map { song("both\($0)", by: "b\($0)") }
        let made = picks([radio("x", 5) + both, both + radio("y", 30)])
        #expect(Set(made.prefix(8).map(\.song.key)).isSuperset(of: both.map(\.key)))
        #expect(made.first { $0.song.key == "both0" }!.reason.contains("in 2 radios"))
    }

    @Test func whatStaysOut() {
        let list = radio("r", 20, artists: 20)
        let taste = Taste((1...3).map { heard("r0", by: "r-artist0", Double($0), seconds: 4, next: true) } + [heard("r1", by: "r-artist1", 0.05)]
            + (2...7).flatMap { s in (1...3).map { heard("bad\(s)", by: "r-artist4", Double($0), seconds: 4, next: true) } }, now: now)
        let xmas = song("Last Christmas", by: "w")
        let keys = Set(picks([list + [xmas]], taste: taste, excluding: ["r2"], muted: ["r-artist3"]).map(\.song.key))
        // Skipped three times, heard minutes ago, in the queue, its artist skipped twice just now, an artist always skipped, out of season.
        #expect(keys.isDisjoint(with: ["r0", "r1", "r2", "r3", "r4", "Last Christmas"]))
        #expect(keys.count == 15)
        #expect(picks(first: song("Jingle Bells", by: "j"), [[xmas]]).count == 1)
    }

    @Test func artistsAreSpread() {
        let list = (0..<40).map { song("s\($0)", by: $0 < 20 ? "often" : "other\($0)") }
        let artists = picks([list]).map(\.song.artistKey)
        #expect(artists.count(where: { $0 == "often" }) <= AutoplayRules.mostByOneArtist + 3)
        for (one, two) in zip(artists, artists.dropFirst()) { #expect(one != two) }
        // Nobody else there: still music.
        #expect(picks([(0..<30).map { song("s\($0)", by: "only") }]).count == 24)
    }

    @Test func theSongRatherThanItsVideo() {
        let made = picks([[song("one", by: "a", isVideo: true)], [song("one", by: "a")]])
        #expect(made.count == 1 && !made[0].song.isVideo)
    }

    @Test func favouritesFromOutsideOnlyWhenTheyFit() {
        let list = radio("r", 12, artists: 12)
        let taste = Taste([], liked: ["near", "far"], artistOf: ["near": "r-artist2", "far": "elsewhere"], now: now)
        let keys = picks([list], favourites: [song("near", by: "r-artist2"), song("far", by: "elsewhere")], taste: taste).map(\.song.key)
        #expect(keys.contains("near") && !keys.contains("far"))
    }

    @Test func whoseRadiosAreAsked() {
        let list = radio("r")
        let taste = Taste([], liked: ["near", "own", "far"], artistOf: ["near": "r-artist2", "own": "seed", "far": "elsewhere"], now: now)
        let liked = [song("near", by: "r-artist2"), song("own", by: "seed"), song("far", by: "elsewhere")]
        var rng = Steps(state: 3)
        let seeds = AutoplayRules.seeds(first: song("seed", by: "seed"), radio: list, finished: [], favourites: liked, taste: taste, using: &rng)
        #expect(Set(seeds.map(\.key)) == ["near", "own"])
        let later = AutoplayRules.seeds(first: song("seed", by: "seed"), radio: list, finished: [list[7], list[3]], favourites: liked, taste: taste, using: &rng)
        #expect(later.count == 2 && later[0] == list[7])
        #expect(AutoplayRules.seeds(first: nil, radio: [], finished: [], favourites: liked, taste: taste, using: &rng).isEmpty)
    }

    @Test func twoSkipsInARowMuteAnArtist() {
        var skips = ArtistSkips()
        let first = skips.skipped("a")
        skips.heard("a")
        let afterHearing = skips.skipped("a")
        let other = skips.skipped("b")
        let second = skips.skipped("a")
        let third = skips.skipped("a")
        #expect([first, afterHearing, other, second] == [false, false, false, true])
        #expect(!third, "only once")
        #expect(skips.muted == ["a"])
        let unnamed = [skips.skipped(""), skips.skipped("")]
        #expect(unnamed == [false, false])
    }
}

/// The same numbers every time.
private struct Steps: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
