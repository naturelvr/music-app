import Foundation
import Observation

/// An artist I follow (Follow on the artist page). Kept on the phone only: no account.
struct SavedArtist: Codable, Equatable, Identifiable, Sendable {
    let id: String
    var name: String
    var photoURL: String?
    let savedAt: Date
}

/// An album, single or EP I saved (+ on the album page).
struct SavedAlbum: Codable, Equatable, Identifiable, Sendable {
    let id: String
    var title: String
    var artist: String
    var artistID: String?
    var kind: ReleaseKind
    var year: Int?
    var artworkURL: String?
    let savedAt: Date
}

/// A YouTube Music playlist I saved (+ on its page or in Search). 0.19.0.
struct SavedPlaylist: Codable, Equatable, Identifiable, Sendable {
    /// The browse id (VL...).
    let id: String
    var title: String
    var owner: String
    var artworkURL: String?
    let savedAt: Date
}

/// Followed artists, saved albums (0.18.0) and saved YouTube playlists (0.19.0), shown in Library: `collections.json` in
/// Application Support, written whole and atomically after every change (as `Playlists`).
@MainActor
@Observable
final class SavedCollections {
    private struct File: Codable {
        var artists: [SavedArtist]
        var albums: [SavedAlbum]
        /// Optional: files written before 0.19.0 have no playlists.
        var playlists: [SavedPlaylist]?
    }

    /// Newest first.
    private(set) var artists: [SavedArtist] = []
    private(set) var albums: [SavedAlbum] = []
    private(set) var playlists: [SavedPlaylist] = []
    private(set) var loadNote = ""

    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private let writeQueue = DispatchQueue(label: "collections.write", qos: .utility)

    init() {
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appending(path: "collections.json")
        load()
    }

    func follows(_ artistID: String) -> Bool {
        artists.contains { $0.id == artistID }
    }

    func hasAlbum(_ albumID: String) -> Bool {
        albums.contains { $0.id == albumID }
    }

    func hasPlaylist(_ playlistID: String) -> Bool {
        playlists.contains { $0.id == playlistID }
    }

    /// Returns true when the artist is now followed.
    @discardableResult
    func toggleFollow(id: String, name: String, photoURL: String?) -> Bool {
        if let index = artists.firstIndex(where: { $0.id == id }) {
            artists.remove(at: index)
            save()
            return false
        }
        artists.insert(SavedArtist(id: id, name: name, photoURL: photoURL, savedAt: Date()), at: 0)
        save()
        return true
    }

    /// Returns true when the album is now saved.
    @discardableResult
    func toggleAlbum(id: String, album: AlbumPage) -> Bool {
        if let index = albums.firstIndex(where: { $0.id == id }) {
            albums.remove(at: index)
            save()
            return false
        }
        albums.insert(SavedAlbum(id: id, title: album.title, artist: album.artist, artistID: album.artistID,
                                 kind: album.kind, year: album.year, artworkURL: album.artworkURL, savedAt: Date()),
                      at: 0)
        save()
        return true
    }

    /// 0.19.0: an album from a Search row (no album page loaded).
    @discardableResult
    func toggleAlbum(_ album: SearchAlbum) -> Bool {
        let release = album.release
        return toggleAlbum(id: release.id, album: AlbumPage(title: release.title, kind: release.kind, year: release.year,
                                                            artist: album.artist, artistID: album.artistID,
                                                            artworkURL: release.artworkURL, tracks: []))
    }

    /// Returns true when the playlist is now saved.
    @discardableResult
    func togglePlaylist(_ playlist: SearchPlaylist) -> Bool {
        if let index = playlists.firstIndex(where: { $0.id == playlist.id }) {
            playlists.remove(at: index)
            save()
            return false
        }
        playlists.insert(SavedPlaylist(id: playlist.id, title: playlist.title, owner: playlist.owner,
                                       artworkURL: playlist.artworkURL, savedAt: Date()), at: 0)
        save()
        return true
    }

    /// Backup import (0.27.0): what is missing. Returns how many.
    func addMissing(artists otherArtists: [SavedArtist], albums otherAlbums: [SavedAlbum],
                    playlists otherPlaylists: [SavedPlaylist]) -> Int {
        let newArtists = BackupMerge.merged(artists, with: otherArtists, key: \.id)
        let newAlbums = BackupMerge.merged(albums, with: otherAlbums, key: \.id)
        let newPlaylists = BackupMerge.merged(playlists, with: otherPlaylists, key: \.id)
        let added = newArtists.added + newAlbums.added + newPlaylists.added
        guard added > 0 else { return 0 }
        artists = newArtists.list.sorted { $0.savedAt > $1.savedAt }
        albums = newAlbums.list.sorted { $0.savedAt > $1.savedAt }
        playlists = newPlaylists.list.sorted { $0.savedAt > $1.savedAt }
        save()
        return added
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            loadNote = "no file yet"
            return
        }
        do {
            let file = try JSONDecoder().decode(File.self, from: data)
            artists = file.artists.sorted { $0.savedAt > $1.savedAt }
            albums = file.albums.sorted { $0.savedAt > $1.savedAt }
            playlists = (file.playlists ?? []).sorted { $0.savedAt > $1.savedAt }
            loadNote = "loaded \(artists.count) artists, \(albums.count) albums, \(playlists.count) playlists"
        } catch {
            let aside = fileURL.deletingLastPathComponent()
                .appending(path: "collections-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: fileURL, to: aside)
            loadNote = "unreadable, kept as \(aside.lastPathComponent): \(error.localizedDescription)"
        }
    }

    private func save() {
        let snapshot = File(artists: artists, albums: albums, playlists: playlists)
        let url = fileURL
        writeQueue.async {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}
