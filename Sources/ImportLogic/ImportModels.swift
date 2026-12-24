import Foundation

/// Import from Spotify, Apple Music and YouTube Music (0.49.0). This folder is pure (Foundation only) and
/// tested on Ubuntu: it reads the services' pages and files, compares songs and keeps the state of an import.
enum ImportService: String, Codable, CaseIterable, Hashable, Sendable {
    case spotify, apple, youtube

    var name: String {
        switch self {
        case .spotify: "Spotify"
        case .apple: "Apple Music"
        case .youtube: "YouTube Music"
        }
    }
}

/// A song as the other service names it.
struct ImportSong: Codable, Hashable, Sendable {
    var title: String
    /// All names, as the service writes them.
    var artist: String
    var album: String?
    /// The length; nil when the file doesn't say.
    var seconds: Double?
    /// Nil: the service's file doesn't say.
    var isExplicit: Bool?
    /// Spotify's id: its song page knows the length.
    var spotifyID: String?
    /// YouTube's lists and files name the exact song.
    var videoID: String?

    /// One search is enough for a song that is in several playlists.
    var key: String {
        if let videoID { return videoID }
        if let spotifyID { return spotifyID }
        return [title, artist, album ?? "", seconds.map { String(Int($0.rounded())) } ?? "", isExplicit.map { $0 ? "e" : "c" } ?? ""]
            .joined(separator: "\n")
    }
}

/// A playlist read from a service's page or file.
struct ServicePlaylist: Equatable, Sendable {
    var name: String
    var songs: [ImportSong]
    /// When each song was added there, if the file says (same order as `songs`).
    var addedAt: [Date?] = []
    /// The service's page shows only the first songs.
    var isCut = false
    /// The service's own number of songs, if it says.
    var total: Int?
}

/// A song on YouTube Music that could be the one looked for.
struct ImportCandidate: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case song
        /// The artist's own music video.
        case officialVideo
        /// Somebody's upload.
        case video
    }

    var videoID: String
    var title: String
    var artist: String
    var album: String?
    /// As YouTube shows it, "3:34".
    var duration: String?
    var artworkURL: String?
    var isExplicit = false
    var kind = Kind.song
    var artistID: String?
    var albumID: String?

    var isVideo: Bool { kind != .song }

    var seconds: Double? {
        guard let duration else { return nil }
        let parts = duration.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        guard !parts.isEmpty, !parts.contains(nil) else { return nil }
        return Double(parts.reduce(0) { $0 * 60 + ($1 ?? 0) })
    }
}

/// Why a song isn't sure. Several can be true.
struct ImportDoubt: Codable, Equatable, Sendable {
    enum Video: String, Codable, Sendable { case official, upload }

    var video: Video?
    /// It is a "live" version, and the one looked for isn't.
    var version: String?
    /// The one looked for is a "live" version, and this isn't.
    var missingVersion: String?
    var isOtherTitle = false
    var isOtherArtist = false
    var maybeClean = false
    /// The length looked for isn't known, and there are versions of different lengths.
    var isLengthUnknown = false
    /// Longer (above 0) or shorter, in whole seconds.
    var secondsOff: Int?
}

struct ImportChoice: Codable, Equatable, Sendable {
    var candidate: ImportCandidate
    /// Nil: sure.
    var doubt: ImportDoubt?
}
