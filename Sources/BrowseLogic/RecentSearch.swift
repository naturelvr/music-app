import Foundation

/// One row of Recent searches: a song or video played from Search, or (0.43.0) an artist, album or
/// playlist opened from it. Pure; the list itself is `RecentSearches`.
struct RecentSearch: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case song, video, artist, album, single, ep, playlist
    }

    /// The video id, or the page's browse id. "videoID" in the file, as before 0.43.0.
    let id: String
    var kind: Kind
    var title: String
    /// The song's or album's artist, the video's channel, the playlist's owner; empty for artists.
    var artist: String
    var album: String?
    var duration: String?
    var artworkURL: URL?
    var isExplicit = false
    /// The album's artist page.
    var artistID: String?
    /// When it came into the list: the list is sorted by it.
    var playedAt: Date

    private enum CodingKeys: String, CodingKey {
        case id = "videoID", kind, title, artist, album, duration, artworkURL, isExplicit, artistID, playedAt
    }

    /// Copies of one song are one row (`SameSong`); everything else is itself only.
    var key: String {
        kind == .song ? SameSong.key(title: title, artist: artist, album: album) : "page\n" + id
    }

    /// Those here and those of the account, each once, newest first (0.55.0). What is here counts where both have it.
    static func merged(_ here: [RecentSearch], _ saved: [RecentSearch], most: Int) -> [RecentSearch] {
        var known = Set<String>()
        return Array((here + saved).filter { known.insert($0.key).inserted }.sorted { $0.playedAt > $1.playedAt }.prefix(most))
    }

    /// The artist, album or playlist, as a Search row; nil for songs and videos.
    var page: SearchItem? {
        let cover = artworkURL?.absoluteString
        switch kind {
        case .song, .video:
            return nil
        case .artist:
            return .artist(BrowseArtist(id: id, name: title, photoURL: cover))
        case .album, .single, .ep:
            let release = BrowseRelease(id: id, title: title, kind: ReleaseKind(rawValue: kind.rawValue) ?? .album,
                                        year: nil, artworkURL: cover)
            return .album(SearchAlbum(release: release, artist: artist, artistID: artistID, isExplicit: isExplicit))
        case .playlist:
            return .playlist(SearchPlaylist(id: id, title: title, owner: artist, artworkURL: cover))
        }
    }
}

extension RecentSearch {
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        // Files written before 0.43.0 hold only songs and don't say so.
        kind = try values.decodeIfPresent(Kind.self, forKey: .kind) ?? .song
        title = try values.decode(String.self, forKey: .title)
        artist = try values.decode(String.self, forKey: .artist)
        album = try values.decodeIfPresent(String.self, forKey: .album)
        duration = try values.decodeIfPresent(String.self, forKey: .duration)
        artworkURL = try values.decodeIfPresent(URL.self, forKey: .artworkURL)
        isExplicit = try values.decode(Bool.self, forKey: .isExplicit)
        artistID = try values.decodeIfPresent(String.self, forKey: .artistID)
        playedAt = try values.decode(Date.self, forKey: .playedAt)
    }

    /// Nil for songs and videos: those come from the player's side.
    init?(page item: SearchItem, openedAt date: Date) {
        switch item {
        case .song:
            return nil
        case let .artist(artist):
            self.init(id: artist.id, kind: .artist, title: artist.name, artist: "",
                      artworkURL: artist.photoURL.flatMap(URL.init(string:)), playedAt: date)
        case let .album(album):
            self.init(id: album.release.id, kind: Kind(rawValue: album.release.kind.rawValue) ?? .album,
                      title: album.release.title, artist: album.artist,
                      artworkURL: album.release.artworkURL.flatMap(URL.init(string:)), isExplicit: album.isExplicit,
                      artistID: album.artistID, playedAt: date)
        case let .playlist(playlist):
            self.init(id: playlist.id, kind: .playlist, title: playlist.title, artist: playlist.owner,
                      artworkURL: playlist.artworkURL.flatMap(URL.init(string:)), playedAt: date)
        }
    }
}
