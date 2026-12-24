import Foundation
import Testing
@testable import QueueLogic

/// A made-up song: a steady beat in four, its first bar at `first`, one key, singing where given.
private func song(bpm: Double = 120, length: Double = 200, first: Double = 0, singing: [ClosedRange<Double>] = [],
                  ends: Double? = nil, tonic: Int? = 0, isMinor: Bool = false, inBar: Int = 4) -> SongMusic {
    let beat = 60 / bpm
    let beats = Array(stride(from: first, through: length, by: beat))
    let whole = SongMusic.Span(from: 0, to: length)
    return SongMusic(length: length, beats: beats, bars: Array(stride(from: first, through: length, by: beat * Double(inBar))),
                     keys: tonic.map { [SongMusic.Key(span: whole, tonic: $0, isMinor: isMinor)] } ?? [],
                     singing: singing.map { SongMusic.Span(from: $0.lowerBound, to: $0.upperBound) },
                     music: SongMusic.Span(from: first, to: ends ?? length))
}

@Suite("DJ: how two songs are mixed")
struct DJRulesTests {
    @Test("Two songs that fit: whole bars, beats together, ending on a bar")
    func fits() {
        let mix = DJRules.mix(from: song(), to: song(bpm: 123, first: 0.5), limit: 6)
        #expect(mix.bars == 3)
        #expect(mix.reason == .fits)
        #expect(abs(mix.start - 194) < 0.01)
        #expect(abs(mix.length - 6) < 0.01)
        #expect(abs(mix.newStart - 0.5) < 0.01)
        // 123 beats a minute, played at 120.
        #expect(abs(mix.rate - 120.0 / 123) < 0.001)
    }

    @Test("Length is the most it takes; under one bar it just fades")
    func limit() {
        #expect(DJRules.mix(from: song(), to: song(), limit: 12).bars == 6)
        #expect(DJRules.mix(from: song(), to: song(), limit: 3).bars == 1)
        let short = DJRules.mix(from: song(), to: song(), limit: 1)
        #expect(short.bars == 0)
        #expect(short.length == 1)
        #expect(short.reason == .shortLength)
    }

    @Test("Never two singers at once: fewer bars")
    func singers() {
        // The old one sings until 2.5 s before its end, the new one from 2 s after its first bar.
        let old = song(singing: [20...197.5]), new = song(bpm: 118, first: 0.5, singing: [2.5...180])
        let mix = DJRules.mix(from: old, to: new, limit: 6)
        #expect(mix.bars == 2)
        #expect(mix.reason == .singers)
        let meet = DJRules.singersMeet(old, new, start: mix.start, newStart: mix.newStart, length: mix.length, rate: mix.rate)
        #expect(meet <= DJRules.mayMeet)
    }

    @Test("Both sing right to the edge: the shortest fade")
    func singersToTheEdge() {
        let mix = DJRules.mix(from: song(singing: [20...200]), to: song(first: 0.5, singing: [0.5...180]), limit: 6)
        #expect(mix.bars == 0)
        #expect(mix.length == 1)
        #expect(mix.reason == .singers)
    }

    @Test("Tempos too far apart: a fade of 3 s at most, at normal speed")
    func tempo() {
        let mix = DJRules.mix(from: song(bpm: 92), to: song(bpm: 128), limit: 6)
        #expect(mix.bars == 0)
        #expect(mix.length == 3)
        #expect(mix.rate == 1)
        #expect(mix.reason == .tempo)
        #expect(DJRules.mix(from: song(bpm: 92), to: song(bpm: 128), limit: 2).length == 2)
    }

    @Test("Twice as fast is the same tempo")
    func doubleTempo() {
        let mix = DJRules.mix(from: song(bpm: 70), to: song(bpm: 142), limit: 8)
        #expect(mix.bars == 2)
        #expect(abs(mix.rate - 140.0 / 142) < 0.001)
    }

    @Test("No steady beat, or none at all: a short fade")
    func noBeat() {
        var free = song()
        free.beats = free.beats.enumerated().map { $1 + ($0 % 3 == 0 ? 0.12 : 0) }
        #expect(DJRules.mix(from: free, to: song(), limit: 6).reason == .noBeat)
        #expect(DJRules.mix(from: song(), to: free, limit: 6).reason == .noBeat)
        var none = song()
        (none.beats, none.bars) = ([], [])
        let mix = DJRules.mix(from: none, to: song(), limit: 6)
        #expect(mix.reason == .noBeat)
        #expect(mix.length == 3)
        #expect(mix.start == 197)
    }

    @Test("Keys that clash, or aren't known: one bar")
    func keys() {
        let old = song()
        for (tonic, isMinor) in [(0, false), (9, true), (7, false), (5, false), (4, true)] {
            #expect(DJRules.mix(from: old, to: song(tonic: tonic, isMinor: isMinor), limit: 6).bars == 3)
        }
        for (tonic, isMinor) in [(6, false), (1, false), (0, true)] {
            let mix = DJRules.mix(from: old, to: song(tonic: tonic, isMinor: isMinor), limit: 6)
            #expect(mix.bars == 1)
            #expect(mix.reason == .keys)
        }
        #expect(DJRules.mix(from: old, to: song(tonic: nil), limit: 6).bars == 1)
    }

    @Test("A waltz after a song in four: one bar")
    func metre() {
        let mix = DJRules.mix(from: song(), to: song(inBar: 3), limit: 6)
        #expect(mix.bars == 1)
        #expect(mix.reason == .metre)
    }

    @Test("A quiet ending is left out, the last word never")
    func quietEnding() {
        let mix = DJRules.mix(from: song(ends: 190), to: song(), limit: 6)
        #expect(mix.bars == 3)
        #expect(abs(mix.start + mix.length - 190) < 0.01)
        // The last word is 1 s after a bar: it ends with the next bar.
        let sung = DJRules.mix(from: song(singing: [20...191], ends: 191), to: song(), limit: 6)
        #expect(sung.bars == 3)
        #expect(abs(sung.start + sung.length - 192) < 0.01)
    }

    @Test("Singing before the new song's first bar is heard, and the bars still meet")
    func pickup() {
        var new = song(first: 1, singing: [0.2...100])
        new.music.from = 0.2
        let mix = DJRules.mix(from: song(), to: new, limit: 6)
        #expect(mix.bars == 2)
        #expect(abs(mix.newStart - 0.2) < 0.01)
        // Its first bar is 0.8 s in and falls on a bar of the old song.
        #expect(abs((mix.start + 0.8).remainder(dividingBy: 2)) < 0.01)
        #expect(abs(mix.start + mix.length - 200) < 0.01)
    }

    @Test("Any two songs: inside the song, not longer than Length, never two singers in a mix")
    func anyPair() {
        var random = Steps(state: 20_261_224)
        for _ in 0..<2000 {
            func made() -> SongMusic {
                let first = Double.random(in: 0...3, using: &random), ends = Double.random(in: 180...200, using: &random)
                let from = Double.random(in: 0...20, using: &random), to = Double.random(in: 150...200, using: &random)
                var one = song(bpm: .random(in: 60...180, using: &random), first: first, singing: [from...to], ends: max(ends, to),
                               tonic: Int.random(in: 0...11, using: &random), isMinor: Bool.random(using: &random))
                one.music.from = min(first, from)
                return one
            }
            let old = made(), new = made(), limit = Double(Int.random(in: 1...12, using: &random))
            let mix = DJRules.mix(from: old, to: new, limit: limit)
            #expect(mix.start >= 0 && mix.newStart >= 0 && mix.length >= 1)
            #expect(mix.length <= limit + 0.2)
            #expect(mix.start + mix.length <= old.length + 0.01)
            #expect(mix.start + mix.length >= (old.singing.map(\.to).max() ?? 0) - DJRules.mayMeet)
            #expect(mix.newStart <= (new.singing.first?.from ?? 0) + DJRules.mayMeet)
            #expect(abs(mix.rate - 1) <= DJRules.tempoRange)
            guard mix.bars > 0 else { continue }
            let meet = DJRules.singersMeet(old, new, start: mix.start, newStart: mix.newStart, length: mix.length, rate: mix.rate)
            #expect(meet <= DJRules.mayMeet)
        }
    }

    @Test("Volumes and bass: from the old song to the new one, never two basses")
    func levels() {
        let mix = DJRules.mix(from: song(), to: song(), limit: 8)
        #expect(DJRules.levels(0, of: mix) == DJRules.Levels(old: 1, new: 0, oldBass: 0, newBass: DJRules.bassOut))
        #expect(DJRules.levels(1, of: mix) == DJRules.Levels(old: 0, new: 1, oldBass: DJRules.bassOut, newBass: 0))
        for step in 0...100 {
            let now = DJRules.levels(Double(step) / 100, of: mix)
            #expect(min(now.oldBass, now.newBass) <= DJRules.bassOut / 2)
            #expect(max(now.old, now.new) > 0.99)
        }
        let fade = DJRules.mix(from: song(bpm: 92), to: song(bpm: 128), limit: 6)
        let middle = DJRules.levels(0.5, of: fade)
        #expect(middle.oldBass == 0 && middle.newBass == 0)
        #expect(abs(middle.old - 0.7071) < 0.001 && abs(middle.new - 0.7071) < 0.001)
    }

    @Test("After the mix the new song goes back to its own speed")
    func rate() {
        let mix = DJRules.mix(from: song(), to: song(bpm: 123), limit: 6)
        #expect(DJRules.rate(of: mix, after: 0) == mix.rate)
        #expect(abs(DJRules.rate(of: mix, after: 4) - (1 + mix.rate) / 2) < 0.0001)
        #expect(DJRules.rate(of: mix, after: 60) == 1)
    }

    /// The same numbers in every run.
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
}

@Suite("DJ: what it knows about a song")
struct SongMusicTests {
    private func levels(_ parts: [(ClosedRange<Double>, Double)]) -> [SongMusic.Level] {
        stride(from: 0, through: 200, by: 0.5).map { time in
            SongMusic.Level(time: time, loudness: parts.first { $0.0.contains(time) }?.1 ?? -80)
        }
    }

    @Test("Silence at the start and a quiet end are left out")
    func music() {
        let found = SongMusic.music(levels: levels([(1...189.9, -10), (190...200, -30)]), loudness: -10, singing: [], length: 200)
        #expect(found == SongMusic.Span(from: 1, to: 189.5))
    }

    @Test("A quiet start belongs to the song, and so does a long quiet end")
    func quietParts() {
        let found = SongMusic.music(levels: levels([(0...12, -32), (12.1...150, -10), (150.1...200, -30)]), loudness: -10,
                                    singing: [], length: 200)
        #expect(found == SongMusic.Span(from: 0, to: 185))
    }

    @Test("Quiet singing belongs to the song")
    func quietSinging() {
        let found = SongMusic.music(levels: levels([(5...189.9, -10), (190...200, -30)]), loudness: -10,
                                    singing: [.init(from: 4, to: 100), .init(from: 180, to: 196)], length: 200)
        #expect(found == SongMusic.Span(from: 4, to: 196))
    }

    @Test("Nothing measured: the whole song")
    func nothing() {
        #expect(SongMusic.music(levels: [], loudness: -10, singing: [], length: 200) == SongMusic.Span(from: 0, to: 200))
    }
}
