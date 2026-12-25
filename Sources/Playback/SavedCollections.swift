import Foundation
import Observation

/// An artist I follow (Follow on the artist page). Kept on the phone and in the account.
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
    /// `collections.json` and its second copy.
    @ObservationIgnored private let file = SafeFile<File>(folder: .applicationSupportDirectory, name: "collections")
    /// After every change (0.43.0: `BrowseStore.keepSaved`; 0.54.0: saved to the account).
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    init() {
        load()
    }

    var loadNote: String { file.note }
    /// False while the file can't be read yet: the lists are empty, but nothing was removed.
    var isLoaded: Bool { !file.isWaiting }

    /// The app came to the front: once more if the file couldn't be opened at launch.
    func loadIfWaiting() {
        if file.isWaiting { load() }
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

    /// "Pick a few artists" (0.53.0): these are followed; those of `before` that aren't among them no more.
    /// Returns how many changed.
    func follow(_ picked: [BrowseArtist], insteadOf before: Set<String>) -> Int {
        let ids = Set(picked.map(\.id))
        let new = picked.filter { !follows($0.id) }
        let gone = artists.filter { before.contains($0.id) && !ids.contains($0.id) }
        guard !(new.isEmpty && gone.isEmpty) else { return 0 }
        artists.removeAll { artist in gone.contains { $0.id == artist.id } }
        let now = Date()
        // The first one picked stands first.
        artists.insert(contentsOf: new.enumerated().map { index, artist in
            SavedArtist(id: artist.id, name: artist.name, photoURL: artist.photoURL,
                        savedAt: now.addingTimeInterval(-Double(index) / 1000))
        }, at: 0)
        save()
        return new.count + gone.count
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

    var isNew: Bool { file.isNew }
    func written() async { await file.written() }

    /// From another device (0.58.0): the lists as they are now.
    func replace(artists: [SavedArtist], albums: [SavedAlbum], playlists: [SavedPlaylist]) {
        self.artists = artists
        self.albums = albums
        self.playlists = playlists
        save()
    }

    /// Signed out (0.54.0).
    func removeAll() {
        artists = []
        albums = []
        playlists = []
        save()
    }

    private func load() {
        guard let saved = file.load() else { return }
        artists = saved.artists.sorted { $0.savedAt > $1.savedAt }
        albums = saved.albums.sorted { $0.savedAt > $1.savedAt }
        playlists = (saved.playlists ?? []).sorted { $0.savedAt > $1.savedAt }
    }

    private func save() {
        file.save(File(artists: artists, albums: albums, playlists: playlists))
        onChange?()
    }
}
