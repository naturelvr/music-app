import Foundation
import Testing
@testable import PlaylistLogic

private struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// "lana/3" is a song of the artist "lana".
private func song(_ key: String, title: String? = nil, album: String? = nil, plays: Int = 0, isVideo: Bool = false,
                  id: String? = nil) -> MixSong {
    MixSong(id: id ?? "id " + key, title: title ?? key, album: album, key: key,
            artistKey: String(key.prefix { $0 != "/" }), isVideo: isVideo, plays: plays)
}

private func songs(_ artist: String, _ count: Int, plays: Int = 0) -> [MixSong] {
    (0 ..< count).map { song("\(artist)/\($0)", plays: plays) }
}

@Suite("Home's mixes: what stays out")
struct MixFilterTests {
    @Test("Christmas songs, by title or album", arguments: [
        "Last Christmas", "Santa Tell Me", "Santa Claus Is Coming To Town", "Jingle Bell Rock", "Jingle Bells",
        "Let It Snow! Let It Snow! Let It Snow!", "All I Want for Christmas Is You", "White Xmas",
    ])
    func christmas(title: String) {
        #expect(MixRules.isChristmas(song("a/1", title: title)))
    }

    @Test("Songs that only sound like it stay", arguments: ["Santa Monica", "Santa Fe", "Snow (Hey Oh)", "Jingle Jangle", "Holy"])
    func notChristmas(title: String) {
        #expect(!MixRules.isChristmas(song("a/1", title: title)))
    }

    @Test("The album counts too")
    func christmasAlbum() {
        #expect(MixRules.isChristmas(song("a/1", title: "My Gift Is You", album: "You Make It Feel Like Christmas")))
    }

    @Test("Other versions", arguments: [
        "Creep (Live at Glastonbury)", "Creep [Acoustic]", "Creep - Live", "Creep (Cover)", "Creep (Slowed + Reverb)", "Creep sped up",
        "Creep Karaoke", "Creep (Tiësto Remix)", "Creep (Official Lyric Video)", "Creep (Instrumental)",
    ])
    func otherVersions(title: String) {
        #expect(MixRules.isOtherVersion(song("a/1", title: title)))
    }

    @Test("Names with such a word stay", arguments: [
        "Live Forever", "Live and Let Die", "Cover Me", "Demons", "Starboy (feat. Daft Punk)", "Zombie (Remastered 2020)", "Undercover",
        "Diary of Jane (Single Version)",
    ])
    func originals(title: String) {
        #expect(!MixRules.isOtherVersion(song("a/1", title: title)))
    }

    @Test("Videos and live albums are out, an album that is only called so stays")
    func videosAndAlbums() {
        #expect(MixRules.isOtherVersion(song("a/1", isVideo: true)))
        #expect(MixRules.isOtherVersion(song("a/1", album: "MTV Unplugged in New York")))
        #expect(MixRules.isOtherVersion(song("a/1", album: "Nightmare (Live)")))
        #expect(!MixRules.isOtherVersion(song("a/1", album: "Live Through This")))
    }
}

@Suite("Home's mixes: which there are")
struct MixChoiceTests {
    @Test("Three artists with the most plays, each with at least four different songs")
    func leads() {
        let recent = songs("few", 3, plays: 50) + songs("b", 4, plays: 2) + songs("a", 5, plays: 9) + songs("d", 4, plays: 1)
            + songs("c", 6, plays: 1)
        let ranking = MixRules.ranking(recent)
        #expect(ranking.map(\.key) == ["few", "a", "b", "c", "d"])
        #expect(ranking[1] == MixRules.Artist(key: "a", plays: 45, songs: 5))
        #expect(MixRules.leads(ranking) == ["a", "b", "c"])
        #expect(MixRules.leads(ranking, having: ["b"]) == ["a", "c"])
        #expect(MixRules.leads(ranking, having: ["x", "y", "z", "q"]).isEmpty)
        #expect(MixRules.leads([]).isEmpty)
    }

    @Test("Same plays: the artist played last first")
    func tie() {
        #expect(MixRules.ranking(songs("b", 1, plays: 3) + songs("a", 1, plays: 3)).map(\.key) == ["b", "a"])
    }

    @Test("Other artists join where they fit best, two at most, and stay out if they fit nowhere")
    func partners() {
        let ranking = ["lana", "weeknd", "billie", "gwen", "metal", "sza", "third"].map { MixRules.Artist(key: $0, plays: 1, songs: 9) }
        let around: [String: MixRules.Surroundings] = [
            "lana": .init(similar: ["billie"], inRadios: ["gwen": 1, "sza": 1, "third": 5]),
            "weeknd": .init(similar: [], inRadios: ["billie": 1, "sza": 4]),
        ]
        let partners = MixRules.partners(of: ["lana", "weeknd"], ranking: ranking, around: around)
        #expect(partners == ["lana": ["billie", "gwen"], "weeknd": ["sza"]])
        #expect(MixRules.partners(of: ["lana"], ranking: ranking, around: [:]).isEmpty)
    }

    @Test("Followed artists: played last first; those with a listening mix only if there aren't enough others")
    func followed() {
        func artist(_ id: String, _ played: TimeInterval?) -> MixRules.Followed {
            .init(id: id, key: id, lastPlayed: played.map { Date(timeIntervalSince1970: $0) })
        }
        let all = [artist("never", nil), artist("never2", nil), artist("old", 1), artist("lead", 9), artist("new", 5)]
        #expect(MixRules.followed(all, leads: ["lead"]) == ["new", "old", "never"])
        #expect(MixRules.followed(all, leads: []) == ["lead", "new", "old"])
        #expect(MixRules.followed(Array(all.suffix(2)), leads: ["lead"]) == ["new", "lead"])
        #expect(MixRules.followed(all, leads: ["lead"], having: ["new"]) == ["old", "never"])
    }

    @Test("The day begins at 4 in the morning")
    func day() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Skopje"))
        func day(_ text: String) throws -> Date { MixRules.day(try Date(text, strategy: .iso8601), calendar: calendar) }
        #expect(try day("2026-12-23T22:00:00+01:00") == day("2026-12-24T03:59:00+01:00"))
        #expect(try day("2026-12-24T03:59:00+01:00") != day("2026-12-24T04:00:00+01:00"))
    }
}

@Suite("Home's mixes: which songs")
struct MixSongsTests {
    @Test("Known songs: only these artists, 15 at most, older ones fill up, no copy twice, no Christmas")
    func known() {
        var rng = SeededRNG(state: 1)
        let recent = songs("lana", 6, plays: 3) + songs("other", 9, plays: 30) + [song("lana/x", title: "White Christmas", plays: 90)]
        let older = [song("lana/0", id: "copy")] + songs("billie", 30)
        let known = MixRules.known(recent, older: older, artists: ["lana", "billie"], using: &rng)
        #expect(known.count == 15)
        #expect(Set(known.map(\.key)).count == 15)
        #expect(Set(known.prefix(6).map(\.key)) == Set(songs("lana", 6).map(\.key)))
        #expect(known.dropFirst(6).allSatisfy { $0.artistKey == "billie" })
        #expect(!known.contains { $0.id == "copy" })
    }

    @Test("Songs played more are picked more often")
    func weights() {
        var often = 0, seldom = 0
        for seed in 0 ..< 200 {
            var rng = SeededRNG(state: UInt64(seed))
            let recent = [song("a/often", plays: 40), song("a/seldom", plays: 1)] + songs("a", 20, plays: 8)
            let known = Set(MixRules.known(recent, older: [], artists: ["a"], using: &rng).map(\.key))
            if known.contains("a/often") { often += 1 }
            if known.contains("a/seldom") { seldom += 1 }
        }
        #expect(often > 190)
        #expect(seldom < often / 2)
    }

    @Test("Top songs: 15 different ones, no live versions")
    func top() {
        var rng = SeededRNG(state: 3)
        let list = [song("a/live", title: "Zombie (Live)"), song("a/0", id: "copy")] + songs("a", 40)
        let top = MixRules.top(list, using: &rng)
        #expect(top.count == 15)
        #expect(Set(top.map(\.key)).count == 15)
        #expect(!top.contains { $0.key == "a/live" })
        #expect(MixRules.top(songs("a", 4), using: &rng).count == 4)
    }

    @Test("Similar songs: near artists and songs in two radios first, two an artist, nothing known")
    func similar() {
        let one = [song("far/1"), song("both/1"), song("near/1"), song("near/2"), song("near/3"), song("known/1"), song("lead/9")]
        let two = [song("far/2"), song("both/1"), song("x/1", isVideo: true)]
        let picked = MixRules.similar([one, two], excluding: ["known/1"], near: ["near"], skipping: "lead", count: 5)
        #expect(picked.map(\.key) == ["both/1", "near/1", "near/2", "far/1", "far/2"])
        #expect(MixRules.similar([one, two], excluding: [], near: [], count: 2).count == 2)
        #expect(MixRules.similar([], excluding: [], near: [], count: 5).isEmpty)
    }

    @Test("Order: both lists over the whole mix, no artist twice in a row")
    func order() {
        let known = songs("lana", 10), new = (0 ..< 20).map { song("new\($0 / 2)/\($0)") }
        let order = MixRules.order(known, new)
        #expect(order.count == 30)
        #expect(Set(order.map(\.key)) == Set((known + new).map(\.key)))
        #expect(order.first?.key == "lana/0")
        #expect(zip(order, order.dropFirst()).allSatisfy { $0.artistKey != $1.artistKey })
        #expect(order.suffix(10).contains { $0.artistKey == "lana" })
        #expect(MixRules.order(songs("a", 3), []).count == 3)
        #expect(MixRules.order([], songs("a", 3)).count == 3)
    }

    @Test("Second line: the partners, then the artists with the most songs")
    func others() {
        let mix = songs("lana", 9) + songs("sza", 1) + songs("billie", 1) + songs("ashe", 2)
        #expect(MixRules.others(in: mix, lead: "lana", partners: ["billie"]) == ["billie", "ashe", "sza"])
        #expect(MixRules.others(in: songs("lana", 9), lead: "lana", partners: []).isEmpty)
    }

    @Test("Covers: four of different artists, video pictures last; one if there aren't four")
    func covers() {
        let video = "https://i.ytimg.com/vi/x/hq720.jpg"
        #expect(MixRules.covers([("a", video), ("a", "1"), ("a", "2"), ("b", "3"), ("c", nil), ("d", "4"), ("e", "5")]) == ["1", "3", "4", "5"])
        #expect(MixRules.covers([("a", "1"), ("a", "2"), ("a", "1"), ("b", "3"), ("c", video)]) == ["1", "3", "2", video])
        #expect(MixRules.covers([("a", "1"), ("b", "2")]) == ["1"])
        #expect(MixRules.covers([("a", nil)]).isEmpty)
    }
}
