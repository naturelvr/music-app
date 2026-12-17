import Foundation
import Observation

/// A song in a playlist: the app's `Song` (no second song model) plus when it was added.
struct PlaylistSong: Codable, Equatable, Identifiable, Sendable {
    var song: Song
    var addedAt: Date

    var id: String { song.videoID }
    var videoId: String { song.videoID }
    var title: String { song.title }
    var artist: String { song.artist }
    var durationText: String? { song.duration }
    var thumbnailURL: URL? { song.artworkURL }
    var isExplicit: Bool { song.isExplicit }
}

/// One of my playlists. `songs` are in the playlist's order: newest added first.
struct Playlist: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var name: String
    let createdAt: Date
    var songs: [PlaylistSong]

    var collage: CollageSelection {
        CollageSelection.make(covers: songs.map { $0.thumbnailURL?.absoluteString })
    }

    /// For the Library's "Recents" order: the newest change (creation or last add).
    var lastChange: Date {
        max(createdAt, songs.map(\.addedAt).max() ?? createdAt)
    }

    func contains(_ videoID: String) -> Bool {
        songs.contains { $0.videoId == videoID }
    }
}

/// My playlists, kept on the phone: `playlists.json` in Application Support (same folder as the
/// other stores; Nikola, 17 Dec), loaded at launch, written atomically after every change (in
/// order, off the main thread), so a crash never leaves a half-written file. Liked songs stay in
/// their own store (`LikedSongs`).
@MainActor
@Observable
final class Playlists {
    /// Newest created first.
    private(set) var all: [Playlist] = []
    /// Debug: what happened at load ("loaded N", "no file", "unreadable: ...").
    private(set) var loadNote = ""

    @ObservationIgnored private let fileURL: URL
    /// Serial: each save is written whole and atomically, in the order made.
    @ObservationIgnored private let writeQueue = DispatchQueue(label: "playlists.write", qos: .utility)

    init() {
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appending(path: "playlists.json")
        load()
    }

    var names: [String] { all.map(\.name) }
    var suggestedName: String { PlaylistNaming.suggestedName(existing: names) }

    func playlist(_ id: UUID) -> Playlist? {
        all.first { $0.id == id }
    }

    /// Creates an empty playlist. Empty or whitespace-only names fall back to the suggestion.
    @discardableResult
    func create(named typed: String, at date: Date = Date()) -> Playlist {
        let name = PlaylistNaming.finalName(typed: typed, existing: names)
        let playlist = Playlist(id: UUID(), name: name, createdAt: date, songs: [])
        all.insert(playlist, at: 0)
        save()
        return playlist
    }

    /// Adds at the top. A song already in the playlist is ignored (returns false).
    @discardableResult
    func add(_ song: Song, to id: UUID, at date: Date = Date()) -> Bool {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return false }
        let result = PlaylistEditing.adding(PlaylistSong(song: song, addedAt: date), to: all[index].songs,
                                            key: \.videoId)
        guard result.added else { return false }
        all[index].songs = result.list
        save()
        return true
    }

    /// Several songs at the top in their order (picker); songs already there are skipped.
    /// Returns how many were added; written once.
    @discardableResult
    func addAll(_ songs: [Song], to id: UUID, at date: Date = Date()) -> Int {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return 0 }
        let result = PlaylistEditing.addingAll(songs.map { PlaylistSong(song: $0, addedAt: date) },
                                               to: all[index].songs, key: \.videoId)
        guard result.added > 0 else { return 0 }
        all[index].songs = result.list
        save()
        return result.added
    }

    @discardableResult
    func remove(_ videoID: String, from id: UUID) -> Bool {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return false }
        let result = PlaylistEditing.removing(videoID, from: all[index].songs, key: \.videoId)
        guard result.removed else { return false }
        all[index].songs = result.list
        save()
        return true
    }

    /// Debug "Clear all playlists" (after a confirm).
    func clearAll() {
        all = []
        save()
    }

    // MARK: File

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            loadNote = "no file yet"
            return
        }
        do {
            var saved = try JSONDecoder().decode([Playlist].self, from: data)
            for i in saved.indices {
                saved[i].songs = PlaylistEditing.deduplicated(saved[i].songs, key: \.videoId)
            }
            all = saved.sorted { $0.createdAt > $1.createdAt }
            loadNote = "loaded \(all.count)"
        } catch {
            // Keep the unreadable file aside instead of overwriting it at the next save.
            let aside = fileURL.deletingLastPathComponent()
                .appending(path: "playlists-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: fileURL, to: aside)
            loadNote = "unreadable, kept as \(aside.lastPathComponent): \(error.localizedDescription)"
        }
    }

    private func save() {
        let snapshot = all
        let url = fileURL
        writeQueue.async {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}
