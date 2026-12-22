import Foundation

/// Crossfade (0.37.0, `design/player-0.35/CROSSFADE.md`): when a song fades into the next one, and
/// how loud both are. Pure; tested on Ubuntu.
enum CrossfadeRules {
    /// Seconds.
    static let length: Double = 6
    /// Started late (the next song loaded slowly), a fade is shorter, but never below this.
    static let shortest: Double = 3
    /// The next song loads into the second player when no more than this is left.
    static let prepareWithin: Double = 16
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

    /// While the next song waits in the second player. `left`: seconds until the song's end.
    static func step(left: Double, loaded: Bool) -> Step {
        if left < shortest || left > prepareWithin + 1 { return .giveUp }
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
