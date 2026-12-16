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
}
