import Foundation

/// UI strings of the Liked songs page (English source; Macedonian in `Resources/Localizable.xcstrings`).
enum PlaylistStrings {
    static let likedTitle = String(localized: "liked.title", defaultValue: "Liked Songs")
    static func songCount(_ count: Int) -> String {
        String(localized: "liked.count", defaultValue: "\(count) songs")
    }
    static let play = String(localized: "playlist.play", defaultValue: "Play")
    static let shuffle = String(localized: "playlist.shuffle", defaultValue: "Shuffle")
    static let download = String(localized: "playlist.download", defaultValue: "Download")
    static let back = String(localized: "playlist.back", defaultValue: "Back")
    static let more = String(localized: "playlist.more", defaultValue: "More")
    static let addSongs = String(localized: "playlist.addSongs", defaultValue: "Add songs")
    static let findLiked = String(localized: "liked.find", defaultValue: "Find in Liked Songs")
    static let moods = [
        String(localized: "mood.moody", defaultValue: "Moody"),
        String(localized: "mood.chill", defaultValue: "Chill"),
        String(localized: "mood.calm", defaultValue: "Calm"),
        String(localized: "mood.slow", defaultValue: "Slow"),
        String(localized: "mood.melancholy", defaultValue: "Melancholy"),
        String(localized: "mood.relaxing", defaultValue: "Relaxing"),
    ]
}
