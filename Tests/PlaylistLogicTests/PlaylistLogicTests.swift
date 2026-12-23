import Foundation
import Testing
@testable import PlaylistLogic

/// Deterministic generator for the seed tests (SplitMix64).
private struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private struct Item: Equatable {
    let id: String
}
private func items(_ ids: String...) -> [Item] { ids.map(Item.init) }
private func key(_ item: Item) -> String { item.id }

@Suite("Playlist naming")
struct NamingTests {
    @Test("No playlists: #1")
    func first() {
        #expect(PlaylistNaming.suggestedName(existing: []) == "My playlist #1")
    }

    @Test("Lowest free number, filling gaps")
    func gap() {
        let names = ["My playlist #1", "My playlist #2", "My playlist #4"]
        #expect(PlaylistNaming.suggestedName(existing: names) == "My playlist #3")
    }

    @Test("Other names do not count; case and spaces are ignored when comparing")
    func caseInsensitive() {
        let names = ["Chill", " my playlist #1 ", "My Playlist #2"]
        #expect(PlaylistNaming.suggestedName(existing: names) == "My playlist #3")
    }

    @Test("Empty and whitespace-only names fall back to the suggestion")
    func emptyFallsBack() {
        #expect(PlaylistNaming.finalName(typed: "", existing: ["My playlist #1"]) == "My playlist #2")
        #expect(PlaylistNaming.finalName(typed: "  \n\t ", existing: []) == "My playlist #1")
    }

    @Test("Typed names are trimmed")
    func trimmed() {
        #expect(PlaylistNaming.finalName(typed: "  Road trip  ", existing: []) == "Road trip")
    }
}

@Suite("Playlist editing")
struct EditingTests {
    @Test("Adding puts the song at the top")
    func addTop() {
        let r = PlaylistEditing.adding(Item(id: "c"), to: items("a", "b"), key: key)
        #expect(r.added)
        #expect(r.list == items("c", "a", "b"))
    }

    @Test("Adding a song already there changes nothing")
    func addDuplicate() {
        let r = PlaylistEditing.adding(Item(id: "b"), to: items("a", "b"), key: key)
        #expect(!r.added)
        #expect(r.list == items("a", "b"))
    }

    @Test("Removing")
    func remove() {
        let r = PlaylistEditing.removing("a", from: items("a", "b"), key: key)
        #expect(r.removed)
        #expect(r.list == items("b"))
        #expect(!PlaylistEditing.removing("x", from: items("a"), key: key).removed)
    }

    @Test("Deduplication keeps the first of each song")
    func dedupe() {
        #expect(PlaylistEditing.deduplicated(items("a", "b", "a", "c", "b"), key: key) == items("a", "b", "c"))
    }
}

@Suite("Collage")
struct CollageTests {
    @Test("No songs: placeholder")
    func empty() {
        #expect(CollageSelection.make(covers: []) == .placeholder)
        #expect(CollageSelection.make(covers: [nil, nil]) == .placeholder)
    }

    @Test("Fewer than four songs: the first cover alone")
    func fewSongs() {
        #expect(CollageSelection.make(covers: ["a", "b", "c"]) == .single("a"))
    }

    @Test("Four distinct covers: 2 x 2 in order")
    func grid() {
        #expect(CollageSelection.make(covers: ["a", "b", "c", "d", "e"]) == .grid(["a", "b", "c", "d"]))
    }

    @Test("Repeated covers (same album) are skipped for the grid")
    func distinct() {
        #expect(CollageSelection.make(covers: ["a", "a", "b", nil, "c", "b", "d"]) == .grid(["a", "b", "c", "d"]))
    }

    @Test("Many songs but fewer than four distinct covers: the first cover alone")
    func notEnoughDistinct() {
        #expect(CollageSelection.make(covers: ["a", "a", "b", "b", "a"]) == .single("a"))
    }

    @Test("First song without a cover: the first cover there is")
    func firstMissing() {
        #expect(CollageSelection.make(covers: [nil, "b"]) == .single("b"))
    }
}

@Suite("Duration text")
struct DurationTests {
    @Test("Parsing m:ss and h:mm:ss")
    func parse() {
        #expect(DurationText.seconds(from: "3:34") == 214)
        #expect(DurationText.seconds(from: "1:02:03") == 3723)
        #expect(DurationText.seconds(from: "x:10") == nil)
        #expect(DurationText.seconds(from: nil) == nil)
        #expect(DurationText.seconds(from: "") == nil)
    }

    @Test("Totals: 0 min, minutes, hours")
    func totals() {
        #expect(DurationText.total([]) == "0 min")
        #expect(DurationText.total(["3:34", nil, "4:00"]) == "8 min")
        #expect(DurationText.format(seconds: 9120) == "2h 32m")
        #expect(DurationText.format(seconds: 3600) == "1h 0m")
    }
}

@Suite("Recommendation seeds")
struct SeedTests {
    @Test("No history: no seeds")
    func none() {
        var rng = SeededRNG(1)
        #expect(RecommendationSeeds.forEmptyPlaylist(recentPlays: [], liked: [], using: &rng).isEmpty)
    }

    @Test("At most three distinct seeds, all from the candidates")
    func threeDistinct() {
        var rng = SeededRNG(7)
        let recent = (0..<30).map { "r\($0)" }
        let liked = ["r1", "l1", "l2"]
        for _ in 0..<50 {
            let seeds = RecommendationSeeds.forEmptyPlaylist(recentPlays: recent, liked: liked, using: &rng)
            #expect(seeds.count == 3)
            #expect(Set(seeds).count == 3)
            #expect(seeds.allSatisfy { Set(recent.prefix(20)).union(liked).contains($0) })
        }
    }

    @Test("Only the last 20 recent plays count")
    func window() {
        var rng = SeededRNG(3)
        let recent = (0..<40).map { "r\($0)" }
        for _ in 0..<100 {
            let seeds = RecommendationSeeds.forEmptyPlaylist(recentPlays: recent, liked: [], using: &rng)
            #expect(seeds.allSatisfy { Int($0.dropFirst())! < 20 })
        }
    }

    @Test("Weighted toward recent plays: the newest is picked far more often than the 20th")
    func weighting() {
        var rng = SeededRNG(11)
        let recent = (0..<20).map { "r\($0)" }
        var newest = 0, oldest = 0
        for _ in 0..<2000 {
            let seeds = RecommendationSeeds.forEmptyPlaylist(recentPlays: recent, liked: [], using: &rng)
            if seeds.contains("r0") { newest += 1 }
            if seeds.contains("r19") { oldest += 1 }
        }
        #expect(newest > oldest * 3)
    }

    @Test("Playlist seeds come from its songs, preferring the newest added")
    func playlistSeeds() {
        var rng = SeededRNG(5)
        let songs = (0..<10).map { "s\($0)" }
        var newest = 0, oldest = 0
        for _ in 0..<2000 {
            let seeds = RecommendationSeeds.forPlaylist(songsNewestFirst: songs, using: &rng)
            #expect(seeds.count == 3)
            #expect(seeds.allSatisfy { songs.contains($0) })
            if seeds.contains("s0") { newest += 1 }
            if seeds.contains("s9") { oldest += 1 }
        }
        #expect(newest > oldest * 2)
    }

    @Test("Fewer songs than seeds: all of them")
    func fewSongs() {
        var rng = SeededRNG(9)
        #expect(Set(RecommendationSeeds.forPlaylist(songsNewestFirst: ["a", "b"], using: &rng)) == ["a", "b"])
    }
}

@Suite("Recommendation merge")
struct MergeTests {
    @Test("Round-robin over the radios")
    func interleave() {
        let merged = RecommendationMerge.interleave([items("a1", "a2"), items("b1", "b2", "b3")], excluding: [], key: key)
        #expect(merged == items("a1", "b1", "a2", "b2", "b3"))
    }

    @Test("Songs already in the playlist and duplicates are removed")
    func excludeAndDedupe() {
        let merged = RecommendationMerge.interleave([items("x", "a", "b"), items("a", "c", "x")],
                                                    excluding: ["x"], key: key)
        #expect(merged == items("a", "c", "b"))
    }

    @Test("Pool is capped")
    func cap() {
        let list = (0..<50).map { Item(id: "i\($0)") }
        #expect(RecommendationMerge.interleave([list], excluding: [], key: key).count == RecommendationMerge.poolSize)
    }

    @Test("Six shown; an added row is replaced at the bottom by the next pool song")
    func takeRefills() {
        var list = RecommendationList(pool: (0..<8).map { Item(id: "p\($0)") }, key: key)
        #expect(list.keys == ["p0", "p1", "p2", "p3", "p4", "p5"])
        let took = list.take("p2")
        #expect(took)
        #expect(list.keys == ["p0", "p1", "p3", "p4", "p5", "p6"])
        let tookMissing = list.take("zz")
        #expect(!tookMissing)
    }

    @Test("Pool empty: the row just leaves")
    func takeWithoutReserve() {
        var list = RecommendationList(pool: items("a", "b"), key: key)
        list.take("a")
        #expect(list.keys == ["b"])
    }

    @Test("Songs added elsewhere leave the shown rows and the reserve")
    func removeAll() {
        var list = RecommendationList(pool: (0..<9).map { Item(id: "p\($0)") }, key: key)
        list.removeAll(in: ["p1", "p6"])
        #expect(list.keys == ["p0", "p2", "p3", "p4", "p5", "p7"])
    }

    @Test("A new pool replaces the reserve, keeps the shown rows and tops them up")
    func replaceReserve() {
        var list = RecommendationList(pool: items("a", "b", "c"), key: key)
        list.replaceReserve(with: items("b", "x", "d", "e", "f", "g", "h"), excluding: ["x"])
        #expect(list.keys == ["a", "b", "c", "d", "e", "f"])
        list.take("a")
        #expect(list.keys == ["b", "c", "d", "e", "f", "g"])
    }

    @Test("Seeds are recomputed after two playlist changes")
    func freshness() {
        var f = SeedFreshness()
        f.playlistChanged()
        #expect(!f.needsNewSeeds)
        f.playlistChanged()
        #expect(f.needsNewSeeds)
        f.seedsPicked()
        #expect(!f.needsNewSeeds)
    }
}

@Suite("Accent hex")
struct AccentHexTests {
    @Test("Default is iOS's blue, 0091FF")
    func defaultValue() {
        #expect(AccentHex.defaultHex == "0091FF")
        #expect(AccentHex.parse(AccentHex.defaultHex) == 0x0091FF)
    }

    @Test("Accepts # and lower case; formats upper case")
    func parseForms() {
        #expect(AccentHex.parse("#7fa8e0") == 0x7FA8E0)
        #expect(AccentHex.parse(" ff0000 ") == 0xFF0000)
        #expect(AccentHex.format(0x00FF0A) == "00FF0A")
    }

    @Test("Invalid hex is rejected")
    func invalid() {
        for bad in ["", "#", "12345", "1234567", "GG0000", "#12 456", "0x7FA8"] {
            #expect(AccentHex.parse(bad) == nil)
        }
    }

    @Test("The old grey becomes the new one; every other saved colour stays")
    func oldGrey() {
        #expect(AccentHex.saved("E0E0E0") == 0xA0A0A5)
        #expect(AccentHex.saved("#e0e0e0") == 0xA0A0A5)
        #expect(AccentHex.saved("E0E0E1") == 0xE0E0E1)
        #expect(AccentHex.saved("7FA8E0") == 0x7FA8E0)
        #expect(AccentHex.saved("grey") == nil)
    }

    @Test("Swatches and normal own colours stay exactly as picked")
    func readableStays() throws {
        for hex in AccentHex.swatches + ["FF6A4D", "FF0000", "00C853", "FF2D92"] {
            let value = try #require(AccentHex.parse(hex))
            #expect(AccentHex.readable(value) == value, "\(hex)")
        }
    }

    @Test("Very dark and very light colours become readable; the hue stays",
          arguments: [0x000000, 0x010000, 0x200008, 0x0000FF, 0x000040, 0x102010, 0x5856D6, 0xFFFFFF, 0xFFFF00, 0xE8FFE8, 0xFFF0F5, 0xE0E0E0] as [UInt32])
    func readableMoves(_ value: UInt32) {
        let moved = AccentHex.readable(value)
        #expect(moved != value)
        #expect(AccentHex.readableRange.contains(AccentHex.luminance(moved)))
        // Picked again, it doesn't move any further.
        #expect(AccentHex.readable(moved) == moved)
        // Only just inside.
        let edge = AccentHex.luminance(value) < 0.3 ? AccentHex.readableRange.lowerBound : AccentHex.readableRange.upperBound
        #expect(abs(AccentHex.luminance(moved) - edge) < 0.01)
        if let before = hue(value), let after = hue(moved) {
            let apart = abs(before - after)
            #expect(min(apart, 360 - apart) < 4, "\(before) became \(after)")
        } else {
            #expect(hue(value) == nil && hue(moved) == nil)
        }
    }

    @Test("Luminance: black 0, white 1")
    func luminance() {
        #expect(AccentHex.luminance(0x000000) == 0)
        #expect(abs(AccentHex.luminance(0xFFFFFF) - 1) < 0.0001)
    }

    /// Degrees; nil for greys.
    private func hue(_ value: UInt32) -> Double? {
        let c = AccentHex.components(value)
        let top = max(c.red, c.green, c.blue), span = top - min(c.red, c.green, c.blue)
        guard span > 0 else { return nil }
        let sixth = top == c.red ? (c.green - c.blue) / span
            : top == c.green ? 2 + (c.blue - c.red) / span : 4 + (c.red - c.green) / span
        return (sixth * 60 + 360).truncatingRemainder(dividingBy: 360)
    }
}
