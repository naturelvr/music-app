import Foundation

/// Plain words for a song that doesn't play (0.26.0). English only.
enum PlaybackStrings {
    static let retry = String(localized: "playback.retry", defaultValue: "Try again")
    /// Between the times while the DJ mixes two songs (0.48.0).
    static let mixing = String(localized: "playback.mixing", defaultValue: "Mixing")

    /// Two or three words: the mini player.
    static func short(_ problem: PlaybackProblem) -> String {
        switch problem {
        case .offline, .connection: String(localized: "playback.short.connection", defaultValue: "No connection")
        case .unavailable: String(localized: "playback.short.unavailable", defaultValue: "Not available")
        case .ageRestricted: String(localized: "playback.short.age", defaultValue: "Age-restricted")
        case .paused: String(localized: "playback.short.paused", defaultValue: "Paused by YouTube")
        case .other: String(localized: "playback.short.other", defaultValue: "Couldn’t play")
        case let .elsewhere(text):
            short([.connection, .offline, .unavailable, .ageRestricted].first { sentence($0) == text } ?? .other)
        }
    }

    /// One line under Now Playing's progress bar.
    static func sentence(_ problem: PlaybackProblem) -> String {
        switch problem {
        case .offline:
            String(localized: "playback.offline", defaultValue: "No connection. Plays when you’re back online.")
        case .connection:
            String(localized: "playback.connection", defaultValue: "No connection. Check your internet and try again.")
        case .unavailable:
            String(localized: "playback.unavailable", defaultValue: "This song isn’t available on YouTube.")
        case .ageRestricted:
            String(localized: "playback.age", defaultValue: "This song is age-restricted, so it can’t play here.")
        case let .paused(until):
            String(format: String(localized: "playback.paused", defaultValue: "YouTube paused playback until %@."), until)
        case .other:
            String(localized: "playback.other", defaultValue: "This song didn’t load. Try again.")
        case let .elsewhere(text): text
        }
    }
}
