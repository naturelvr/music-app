import Foundation

/// Queue strings (English only).
/// Build A: the Now Playing transport buttons' accessibility labels.
enum QueueStrings {
    static let previous = String(localized: "queue.previous", defaultValue: "Previous song")
    static let next = String(localized: "queue.next", defaultValue: "Next song")
    static let shuffleOn = String(localized: "queue.shuffleOn", defaultValue: "Shuffle: on")
    static let shuffleOff = String(localized: "queue.shuffleOff", defaultValue: "Shuffle: off")
    static let repeatOff = String(localized: "queue.repeatOff", defaultValue: "Repeat: off")
    static let repeatAll = String(localized: "queue.repeatAll", defaultValue: "Repeat: all")
    static let repeatOne = String(localized: "queue.repeatOne", defaultValue: "Repeat: one song")

    static func shuffle(on: Bool) -> String { on ? shuffleOn : shuffleOff }

    static func repeatLabel(_ mode: RepeatMode) -> String {
        switch mode {
        case .off: repeatOff
        case .all: repeatAll
        case .one: repeatOne
        }
    }

    // MARK: Queue page

    static let title = String(localized: "queue.title", defaultValue: "Queue")
    static let clear = String(localized: "queue.clear", defaultValue: "Clear")
    static let autoplay = String(localized: "queue.autoplay", defaultValue: "AutoPlay")
    static let crossfade = String(localized: "queue.crossfade", defaultValue: "Crossfade")
    static let remove = String(localized: "queue.remove", defaultValue: "Remove")
    static let video = String(localized: "queue.video", defaultValue: "Video")
    static let dragHandle = String(localized: "queue.dragHandle", defaultValue: "Reorder")
    static let play = String(localized: "queue.play", defaultValue: "Play")
    static let pause = String(localized: "queue.pause", defaultValue: "Pause")

    // Sleep timer
    static let sleepTitle = String(localized: "sleep.title", defaultValue: "Sleep timer")
    /// Under "Sleep timer" while it runs: the end time never gets old in an open menu.
    static func sleepUntil(_ time: String) -> String {
        String(localized: "sleep.until", defaultValue: "Until \(time)")
    }
    static func sleepMinutes(_ minutes: Int) -> String {
        String(localized: "sleep.minutes", defaultValue: "\(minutes) minutes")
    }
    static let sleepHour = String(localized: "sleep.hour", defaultValue: "1 hour")
    static let sleepEndOfTrack = String(localized: "sleep.endOfTrack", defaultValue: "End of track")
    static let sleepTurnOff = String(localized: "sleep.turnOff", defaultValue: "Turn off timer")

    static func sleepOption(_ choice: SleepChoice) -> String {
        switch choice {
        case .minutes(60): sleepHour
        case let .minutes(m): sleepMinutes(m)
        case .endOfTrack: sleepEndOfTrack
        }
    }

    // Liked songs "..." menu
    static let menuShare = String(localized: "menu.share", defaultValue: "Share")
    static let menuAddToQueue = String(localized: "menu.addToQueue", defaultValue: "Add to Queue")
    static let menuAddToPlaylist = String(localized: "menu.addToPlaylist", defaultValue: "Add to other playlist")
}
