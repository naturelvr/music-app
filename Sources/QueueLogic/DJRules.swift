import Foundation

/// The DJ, part of Crossfade (0.47.0, HISTORY.md "DJ"): how one song goes over into the next. When it isn't
/// sure it does less: fewer bars, or a short fade. Pure; tested on Ubuntu.
enum DJRules {
    struct Mix: Equatable, Sendable {
        /// Seconds into the old song when the new one starts.
        var start: Double
        /// Where the new song starts.
        var newStart: Double
        /// How long both play. Then the old song is gone.
        var length: Double
        /// Whole bars mixed on the beat; 0: just a fade.
        var bars: Int
        /// One beat of the old song; 0 for a fade.
        var beat: Double
        /// The new song's speed during the mix, so that its beats meet the old song's. 1 for a fade.
        var rate: Double
        var reason: Reason

        /// For the debug log.
        var summary: String {
            let what = bars > 0 ? "\(bars) \(bars == 1 ? "bar" : "bars") on the beat" : "a fade"
            return what + String(format: ", %.1f s from %.1f s, the new song from %.1f s at %.3f, ", length, start, newStart, rate) + reason.rawValue
        }
    }

    /// Why it isn't more, for the debug log.
    enum Reason: String, Sendable {
        case fits, singers, keys, metre, tempo
        case noBeat = "no steady beat"
        case shortLength = "Length is under one bar"
    }

    /// The new song may be played this much faster or slower.
    static let tempoRange = 0.06
    /// The longest fade when the tempos are too far apart, and when no bar fits.
    static let tempoFade: Double = 3
    static let shortFade: Double = 2
    /// Beats and key are read from this many seconds at the old song's end and the new one's start.
    static let window: Double = 20
    /// Two singers may meet this long: the times of the singing aren't exact.
    static let mayMeet: Double = 0.25
    /// The new song goes back to its own speed within this many seconds after the mix.
    static let rateReturn: Double = 8

    /// `limit`: Crossfade's Length, the longest a mix may take.
    static func mix(from old: SongMusic, to new: SongMusic, limit: Double) -> Mix {
        let end = SongMusic.Span(from: old.music.to - window, to: old.music.to)
        let begin = SongMusic.Span(from: new.music.from, to: new.music.from + window)
        let lines = old.bars.filter { $0 <= min(old.music.to + mayMeet, old.length) }
        guard let oldBeat = old.beat(in: end), let newBeat = new.beat(in: begin),
              let newBar = new.bars.first(where: { $0 >= new.music.from - 0.05 }),
              lines.count >= 3, let last = lines.last else {
            return fade(from: old, to: new, longest: min(limit, tempoFade), because: .noBeat)
        }
        // Twice or half as fast is the same tempo: every second beat meets.
        var rate = newBeat / oldBeat
        while rate > 2.0.squareRoot() { rate /= 2 }
        while rate < 0.5.squareRoot() { rate *= 2 }
        guard abs(rate - 1) <= tempoRange else {
            return fade(from: old, to: new, longest: min(limit, tempoFade), because: .tempo)
        }

        let steps = zip(lines.dropFirst(), lines).map { $0 - $1 }.suffix(8).sorted()
        let bar = steps[steps.count / 2]
        // The mix ends on a bar of the old song, after its last word.
        var stops = lines
        if old.singing.contains(where: { $0.to > last + mayMeet }) { stops.append(last + bar) }
        guard let stop = stops.last, stop <= old.length else {
            return fade(from: old, to: new, longest: min(limit, shortFade), because: .singers)
        }

        // What the new song has before its first bar is heard if it is singing, or longer than a bar.
        let sings = new.singing.contains { $0.from < newBar - mayMeet }
        let lead = sings || newBar - new.music.from > bar ? newBar - new.music.from : 0
        let newStart = newBar - lead
        let most = Int((limit + 0.05 - lead / rate) / bar)
        guard most >= 1 else {
            return fade(from: old, to: new, longest: min(limit, shortFade), because: .shortLength)
        }

        let whole = SongMusic.Span(from: stop - Double(most) * bar, to: stop)
        let newPart = SongMusic.Span(from: newStart, to: newStart + whole.to - whole.from)
        let keysFit = if let one = old.key(in: whole), let other = new.key(in: newPart) { one.fits(other) } else { false }
        let metresFit = hasThree(beat: oldBeat, bar: bar) == hasThree(beat: newBeat, bar: barLength(new, from: newBar) ?? 4 * newBeat)

        // Not sure, or not right together: one bar.
        var bars = keysFit && metresFit ? most : 1
        var reason: Reason = bars == most ? .fits : metresFit ? .keys : .metre
        while bars >= 1 {
            let index = stops.count - 1 - bars
            if index >= 0 {
                let start = stops[index] - lead / rate
                let length = stop - start
                let isEven = abs(stop - stops[index] - Double(bars) * bar) <= 0.1
                if isEven, start >= 0, singersMeet(old, new, start: start, newStart: newStart, length: length, rate: rate) <= mayMeet {
                    return Mix(start: start, newStart: newStart, length: length, bars: bars, beat: oldBeat, rate: rate, reason: reason)
                }
            }
            bars -= 1
            reason = .singers
        }
        return fade(from: old, to: new, longest: min(limit, shortFade), because: .singers)
    }

    /// Only the volume changes. Shorter if both would sing, but at least a second.
    private static func fade(from old: SongMusic, to new: SongMusic, longest: Double, because reason: Reason) -> Mix {
        var length = min(longest, old.music.to)
        while length > 1,
              singersMeet(old, new, start: old.music.to - length, newStart: new.music.from, length: length, rate: 1) > mayMeet {
            length = max(1, length - 0.25)
        }
        return Mix(start: old.music.to - length, newStart: new.music.from, length: length, bars: 0, beat: 0, rate: 1, reason: reason)
    }

    /// How long both sing at once.
    static func singersMeet(_ old: SongMusic, _ new: SongMusic, start: Double, newStart: Double, length: Double,
                            rate: Double) -> Double {
        let mix = SongMusic.Span(from: start, to: start + length)
        // The new song's singing, on the old song's clock.
        let other = new.singing.map {
            SongMusic.Span(from: max(mix.from, start + ($0.from - newStart) / rate), to: min(mix.to, start + ($0.to - newStart) / rate))
        }.filter { $0.to > $0.from }
        return old.singing.reduce(0) { sum, one in other.reduce(sum) { $0 + one.shared(with: $1) } }
    }

    /// A waltz and a song in four don't go together for long.
    private static func hasThree(beat: Double, bar: Double) -> Bool {
        Int((bar / beat).rounded()) % 3 == 0
    }

    private static func barLength(_ song: SongMusic, from first: Double) -> Double? {
        let lines = song.bars.filter { $0 >= first }.prefix(9)
        let steps = zip(lines.dropFirst(), lines).map { $0 - $1 }.sorted()
        return steps.isEmpty ? nil : steps[steps.count / 2]
    }

    struct Levels: Equatable, Sendable {
        /// Volumes, 0 to 1.
        var old: Double
        var new: Double
        /// The bass of each, in dB; 0: as recorded.
        var oldBass: Double
        var newBass: Double
    }

    static let bassOut: Double = -30

    /// At `progress` (0 to 1) of the mix. On the beat: the new song comes in without its bass, the bass
    /// changes over half-way within one beat, then the old song goes. A fade: as Crossfade.
    static func levels(_ progress: Double, of mix: Mix) -> Levels {
        let p = min(max(progress, 0), 1)
        guard mix.bars > 0 else {
            let fade = CrossfadeRules.levels(p)
            return Levels(old: Double(fade.old), new: Double(fade.new), oldBass: 0, newBass: 0)
        }
        let swap = min(max((p - 0.5) / max(mix.beat / mix.length, 0.01), 0), 1)
        return Levels(old: p == 1 ? 0 : cos(max(0, p - 0.5) * .pi), new: p >= 0.5 ? 1 : sin(p * .pi),
                      oldBass: bassOut * swap, newBass: bassOut * (1 - swap))
    }

    /// The new song's speed this many seconds after the mix: slowly back to its own.
    static func rate(of mix: Mix, after seconds: Double) -> Double {
        let p = min(max(seconds / rateReturn, 0), 1)
        return mix.rate + (1 - mix.rate) * p
    }
}
