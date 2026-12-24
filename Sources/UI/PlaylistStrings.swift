import Foundation

/// UI strings of the Liked songs page (English only).
enum PlaylistStrings {
    static let likedTitle = String(localized: "liked.title", defaultValue: "Liked Songs")
    static func songCount(_ count: Int) -> String {
        count == 1 ? String(localized: "liked.count.one", defaultValue: "1 song")
            : String(localized: "liked.count", defaultValue: "\(count) songs")
    }
    static let play = String(localized: "playlist.play", defaultValue: "Play")
    static let shuffle = String(localized: "playlist.shuffle", defaultValue: "Shuffle")
    static let back = String(localized: "playlist.back", defaultValue: "Back")
    static let more = String(localized: "playlist.more", defaultValue: "More")
    static let findLiked = String(localized: "liked.find", defaultValue: "Find in Liked Songs")
}
