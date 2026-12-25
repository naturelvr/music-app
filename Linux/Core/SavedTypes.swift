// What the iPhone saves, in the shape it has there. Its own files also need UIKit or files of their own
// (`Sources/Playback/PlayHistory.swift`, `LikedSongs.swift`, `SavedCollections.swift`).
import Foundation

struct SavedArtist: Decodable, Sendable {
    let id: String
    var name: String
    var photoURL: String?
    let savedAt: Date
}

struct SavedAlbum: Decodable, Sendable {
    let id: String
    var title: String
    var artist: String
    var kind: ReleaseKind
    var artworkURL, artistID: String?
    var year: Int?
    let savedAt: Date
}

struct SavedPlaylist: Decodable, Sendable {
    let id: String
    var title: String
    var owner: String
    var artworkURL: String?
    let savedAt: Date
}

@MainActor
final class LikedSongs {
    struct Entry: Decodable, Sendable {
        let videoID: String
        var title: String
        var artist: String
        var album: String?
        var duration: String?
        var artworkURL: URL?
        var isExplicit: Bool
        var likedAt: Date

        var song: Song {
            Song(videoID: videoID, title: title, artist: artist, album: album, duration: duration, artworkURL: artworkURL, isExplicit: isExplicit)
        }
    }
    var entries: [Entry] = []
}

@MainActor
final class PlayHistory {
    struct Entry: Decodable, Sendable {
        let videoID: String
        var title: String
        var artist: String
        var album: String?
        var duration: String?
        var artworkURL: URL?
        var playCount: Int
        var lastPlayed: Date

        var song: Song {
            Song(videoID: videoID, title: title, artist: artist, album: album, duration: duration, artworkURL: artworkURL)
        }
    }

    /// Every play, one a line.
    struct Lines: Sendable {
        var all = ""
        func text() async -> String { all }
    }
    /// Newest first.
    var entries: [Entry] = []
    var log = Lines()
    let listening = Listening()
}
