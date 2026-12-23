import Foundation

/// Artist and album pages (Phase 5, build 2, 0.18.0): what the app reads from YouTube Music's
/// `browse`, `next` and `search` answers. Pure and tested on Ubuntu with trimmed real answers
/// (Tests/BrowseLogicTests/Fixtures, fetched 20 Dec 2026 with hl=en).

/// A song row of an artist page, an album or a list. Becomes the app's `Song`.
struct BrowseTrack: Hashable, Sendable, Codable {
    var videoID: String
    var title: String
    /// The row's artist text ("A & B"); album rows have none (the album's artist is used).
    var artist: String
    var artistID: String?
    var album: String?
    var albumID: String?
    /// "3:34" when the row has it (album and list rows; the artist page's top songs don't).
    var duration: String?
    var artworkURL: String?
    /// "1.6B plays" as YouTube Music writes it.
    var plays: String?
    var isExplicit: Bool = false
    /// 0.43.0, Search: a video, not a song; `artist` is its channel.
    var isVideo: Bool = false
}

enum ReleaseKind: String, Hashable, Sendable, Codable {
    case album, single, ep
}

/// An album, single or EP tile.
struct BrowseRelease: Hashable, Sendable, Identifiable {
    /// The album page id (MPREb_...).
    var id: String
    var title: String
    var kind: ReleaseKind
    var year: Int?
    var artworkURL: String?
}

/// A playlist tile ("Featured on", "Playlists by ...").
struct BrowseTile: Hashable, Sendable, Identifiable {
    var id: String
    var title: String
    var subtitle: String
    var artworkURL: String?
}

/// An artist tile ("Fans might also like") or a search top result.
struct BrowseArtist: Hashable, Sendable, Identifiable {
    /// The artist page id (UC...).
    var id: String
    var name: String
    var photoURL: String?
}

/// A "more" link: a browse id and its params.
struct BrowseLink: Hashable, Sendable {
    var browseID: String
    var params: String?
}

struct ArtistPage: Equatable, Sendable {
    var name: String
    /// The header photo (the largest size given; wide 12:5, the app asks the image server for a
    /// centre crop at the header's size).
    var photoURL: String?
    /// "122M" from "122M monthly audience".
    var listeners: String?
    var about: String?
    var topSongs: [BrowseTrack]
    /// The full top songs list (a playlist, about 100 songs).
    var topSongsLink: BrowseLink?
    var albums: [BrowseRelease]
    var albumsLink: BrowseLink?
    var singles: [BrowseRelease]
    var singlesLink: BrowseLink?
    var featured: [BrowseTile]
    var playlists: [BrowseTile]
    var related: [BrowseArtist]
}

struct AlbumPage: Equatable, Sendable, Codable {
    var title: String
    var kind: ReleaseKind
    var year: Int?
    var artist: String
    var artistID: String?
    var artworkURL: String?
    /// Only playable tracks (rows without a video id are left out).
    var tracks: [BrowseTrack]
}

/// The artist and album of a song, from the `next` answer for its video id.
struct SongLinks: Equatable, Sendable {
    var artistID: String?
    var artistName: String?
    var albumID: String?
    var albumTitle: String?
}

enum BrowseParseError: Error, Equatable {
    case notJSON
    /// The answer isn't the expected page; `shape` names its top-level keys.
    case unexpected(shape: String)
}
