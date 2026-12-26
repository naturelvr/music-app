import Foundation

/// Why the current song doesn't play, for the plain sentence in Now Playing and the few words in
/// the mini player (0.26.0). The raw error stays on the debug screen.
enum PlaybackProblem: Equatable, Sendable {
    /// Waiting for the network; playback goes on by itself.
    case offline
    /// The connection failed and the automatic tries are used up.
    case connection
    /// YouTube: not available (here).
    case unavailable
    case ageRestricted
    /// Bot check: YouTube is left alone until then.
    case paused(until: String)
    /// Anything else, a song that took too long included.
    case other
    /// In the words of the other device that plays (0.59.0).
    case elsewhere(String)

    /// `isNetwork`: a network error in the chain (not YouTube refusing the link).
    static func from(ageRestricted: Bool, unavailable: Bool, isNetwork: Bool) -> PlaybackProblem {
        if ageRestricted { return .ageRestricted }
        if unavailable { return .unavailable }
        return isNetwork ? .connection : .other
    }
}
