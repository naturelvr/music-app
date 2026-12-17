import Foundation

/// Queue strings (English source; Macedonian in `Resources/Localizable.xcstrings`).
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

    // MARK: Build B (0.14.0): Queue sheet, edit mode, sleep timer, Liked songs menu

    static let title = String(localized: "queue.title", defaultValue: "Queue")
    static let playing = String(localized: "queue.playing", defaultValue: "Playing")
    static let edit = String(localized: "queue.edit", defaultValue: "Edit")
    static let editTitle = String(localized: "queue.editTitle", defaultValue: "Edit Queue")
    static let closeEdit = String(localized: "queue.closeEdit", defaultValue: "Done editing")
    static let nextInQueue = String(localized: "queue.nextInQueue", defaultValue: "Next in queue")
    static let recommended = String(localized: "queue.recommended", defaultValue: "Next up: Recommended tracks")
    static let shuffleButton = String(localized: "queue.shuffleButton", defaultValue: "Shuffle")
    static let repeatButton = String(localized: "queue.repeatButton", defaultValue: "Repeat")
    static let repeatOneButton = String(localized: "queue.repeatOneButton", defaultValue: "Repeat One")
    static let timerButton = String(localized: "queue.timerButton", defaultValue: "Timer")
    static let moveUp = String(localized: "queue.moveUp", defaultValue: "Move up")
    static let remove = String(localized: "queue.remove", defaultValue: "Remove")
    static let clearSelection = String(localized: "queue.clearSelection", defaultValue: "Clear selection")
    static let video = String(localized: "queue.video", defaultValue: "Video")
    static let dragHandle = String(localized: "queue.dragHandle", defaultValue: "Reorder")
    static let play = String(localized: "queue.play", defaultValue: "Play")
    static let pause = String(localized: "queue.pause", defaultValue: "Pause")

    /// The queue's context, shown after "Playing" (stable English names from `QueueContext`).
    static func contextName(_ name: String) -> String {
        switch name {
        case QueueContext.likedSongs: String(localized: "queue.context.liked", defaultValue: "Liked Songs")
        case QueueContext.recentSearches: String(localized: "queue.context.recentSearches", defaultValue: "Recent searches")
        case QueueContext.recentlyPlayed: String(localized: "queue.context.recentlyPlayed", defaultValue: "Recently played")
        case QueueContext.quickPicks: String(localized: "queue.context.quickPicks", defaultValue: "Quick picks")
        case QueueContext.debug: String(localized: "queue.context.debug", defaultValue: "Debug")
        case QueueContext.recommended: String(localized: "queue.context.recommended", defaultValue: "Recommended songs")
        default: name
        }
    }

    // Sleep timer
    static let sleepTitle = String(localized: "sleep.title", defaultValue: "Sleep timer")
    static func sleepMinutesLeft(_ minutes: Int) -> String {
        String(localized: "sleep.minutesLeft", defaultValue: "Sleep timer - \(minutes) min left")
    }
    static let sleepEndOfTrackTitle = String(localized: "sleep.endOfTrackTitle", defaultValue: "Sleep timer - end of track")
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
    static let menuExclude = String(localized: "menu.exclude", defaultValue: "Exclude playlist from your taste profile")
}
