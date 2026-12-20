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

/// Followed artists and saved albums (0.18.0), shown in Library: `collections.json` in
/// Application Support, written whole and atomically after every change (as `Playlists`).
@MainActor
@Observable
final class SavedCollections {
    private struct File: Codable {
        var artists: [SavedArtist]
        var albums: [SavedAlbum]
    }

    /// Newest first.
    private(set) var artists: [SavedArtist] = []
    private(set) var albums: [SavedAlbum] = []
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

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            loadNote = "no file yet"
            return
        }
        do {
            let file = try JSONDecoder().decode(File.self, from: data)
            artists = file.artists.sorted { $0.savedAt > $1.savedAt }
            albums = file.albums.sorted { $0.savedAt > $1.savedAt }
            loadNote = "loaded \(artists.count) artists, \(albums.count) albums"
        } catch {
            let aside = fileURL.deletingLastPathComponent()
                .appending(path: "collections-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: fileURL, to: aside)
            loadNote = "unreadable, kept as \(aside.lastPathComponent): \(error.localizedDescription)"
        }
    }

    private func save() {
        let snapshot = File(artists: artists, albums: albums)
        let url = fileURL
        writeQueue.async {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}
