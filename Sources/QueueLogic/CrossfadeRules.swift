import Foundation

/// Crossfade (0.37.0, `design/player-0.35/CROSSFADE.md`): when a song fades into the next one, and
/// how loud both are. Pure; tested on Ubuntu.
enum CrossfadeRules {
    /// Whole seconds, chosen in Settings > Playback (0.38.0).
    static let lengths = 1...12
    static let defaultLength = 6

    /// The stored length, in range; missing: 6 s.
    static func length(stored: Int?) -> Double {
        Double(min(max(stored ?? defaultLength, lengths.lowerBound), lengths.upperBound))
    }

    /// Started late (the next song loaded slowly), a fade is shorter, but never below this.
    static func shortest(for length: Double) -> Double { min(3, length / 2) }
    /// The next song loads into the second player when no more than this is left: 10 s before the fade.
    static func prepareWithin(for length: Double) -> Double { length + 10 }
    /// Shorter songs never fade.
    static let shortestSong: Double = 30
    /// How long the old song stays at full volume while the new one doesn't sound yet.
    static let soundWait: Double = 1

    struct Situation {
        var isOn = true
        var repeatsOne = false
        /// Sleep timer "End of track", or playback stops after this song.
        var stopsAfterSong = false
        var hasNext = true
        /// The next song is loaded in the first player, ready to follow without a fade.
        var nextIsReady = true
        var length: Double?
        var nextLength: Double?
        var isOnAirPlay = false
    }

    /// Why there is no fade after this song, for the log; nil: it fades.
    static func obstacle(_ s: Situation) -> String? {
        if !s.isOn { return "off" }
        if s.repeatsOne { return "repeat one" }
        if s.stopsAfterSong { return "playback stops after this song" }
        if !s.hasNext { return "no next song" }
        if s.isOnAirPlay { return "AirPlay" }
        guard let length = s.length, let next = s.nextLength else { return "unknown length" }
        if length < shortestSong || next < shortestSong { return "short song" }
        if !s.nextIsReady { return "next song not ready" }
        return nil
    }

    enum Step: Equatable {
        case wait
        /// Fade now, over this many seconds.
        case fade(Double)
        /// Too late, or moved away from the end: no fade from this preparation.
        case giveUp
    }

    /// While the next song waits in the second player. `left`: seconds until the song's end; `length`:
    /// the fade's.
    static func step(left: Double, length: Double, loaded: Bool) -> Step {
        if left < shortest(for: length) || left > prepareWithin(for: length) + 1 { return .giveUp }
        if left > length { return .wait }
        return loaded ? .fade(left) : .wait
    }

    /// Volumes at `progress` (0 to 1) of the fade. Equal power: the middle isn't quieter.
    static func levels(_ progress: Double) -> (old: Float, new: Float) {
        let p = min(max(progress, 0), 1)
        if p == 1 { return (0, 1) }
        return (Float(cos(p * .pi / 2)), Float(sin(p * .pi / 2)))
    }
}
