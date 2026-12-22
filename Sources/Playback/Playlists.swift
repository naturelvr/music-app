import Foundation
import Observation
import UIKit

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
    /// 0.20.0 (Name & details). Optional, so files from before still load.
    var description: String?
    /// 0.20.0: a photo picked in Name & details, a JPEG in `PlaylistCovers/` (the file name changes
    /// with each new photo). nil: the 2 x 2 collage.
    var coverFile: String?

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
    @ObservationIgnored private let coversFolder: URL
    /// Picked covers, read at launch and after each pick.
    private var covers: [UUID: UIImage] = [:]
    /// Serial: each save is written whole and atomically, in the order made.
    @ObservationIgnored private let writeQueue = DispatchQueue(label: "playlists.write", qos: .utility)

    init() {
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appending(path: "playlists.json")
        coversFolder = folder.appending(path: "PlaylistCovers")
        load()
        for playlist in all {
            guard let file = playlist.coverFile,
                  let image = UIImage(contentsOfFile: coversFolder.appending(path: file).path(percentEncoded: false))
            else { continue }
            covers[playlist.id] = image
        }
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
        let playlist = Playlist(id: UUID(), name: name, createdAt: date, songs: [], description: nil, coverFile: nil)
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

    /// Several songs at once (picker, untick); written once. Returns how many left.
    @discardableResult
    func removeAll(_ videoIDs: [String], from id: UUID) -> Int {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return 0 }
        let gone = Set(videoIDs)
        let kept = all[index].songs.filter { !gone.contains($0.videoId) }
        let removed = all[index].songs.count - kept.count
        guard removed > 0 else { return 0 }
        all[index].songs = kept
        save()
        return removed
    }

    /// Edit playlist's Save: `order` (the sheet's list) replaces the songs the sheet opened with
    /// (`original`); a song added meanwhile (from Now Playing's picker) stays at the top.
    func applyEdit(original: [String], order: [String], to id: UUID) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        let songs = all[index].songs
        let byID = Dictionary(songs.map { ($0.videoId, $0) }, uniquingKeysWith: { a, _ in a })
        let opened = Set(original)
        let fresh = songs.filter { !opened.contains($0.videoId) }
        all[index].songs = fresh + order.compactMap { byID[$0] }
        save()
    }

    /// Name & details' Save. `cover`: a new photo (JPEG data) or nil to keep the current one.
    func updateDetails(_ id: UUID, name: String, description: String?, cover: Data?) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index].name = name
        all[index].description = description
        if let cover {
            let old = all[index].coverFile
            let file = "\(id.uuidString)-\(Int(Date().timeIntervalSince1970)).jpg"
            let url = coversFolder.appending(path: file)
            do {
                try FileManager.default.createDirectory(at: coversFolder, withIntermediateDirectories: true)
                try cover.write(to: url, options: .atomic)
                all[index].coverFile = file
                covers[id] = UIImage(data: cover)
                if let old { try? FileManager.default.removeItem(at: coversFolder.appending(path: old)) }
            } catch {
                loadNote = "cover not saved: \(error.localizedDescription)"
            }
        }
        save()
    }

    /// Delete playlist (after the alert). Its cover file goes too.
    func delete(_ id: UUID) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        if let file = all[index].coverFile {
            try? FileManager.default.removeItem(at: coversFolder.appending(path: file))
        }
        covers[id] = nil
        all.remove(at: index)
        save()
    }

    // MARK: Backup (0.27.0)

    /// The picked photos' files by playlist id.
    var coverURLs: [String: URL] {
        var urls: [String: URL] = [:]
        for playlist in all {
            if let file = playlist.coverFile { urls[playlist.id.uuidString] = coversFolder.appending(path: file) }
        }
        return urls
    }

    /// Import: missing playlists come back with their photo; one that is already here only gets the
    /// songs it lacks, at the end. Returns how many of each were added.
    func addMissing(_ backup: [Playlist], covers photos: [String: Data]) -> (playlists: Int, songs: Int) {
        var songs = 0
        let here = Set(all.map(\.id))
        let result = BackupMerge.merged(all, with: backup, key: \.id.uuidString) { mine, other in
            let merged = BackupMerge.merged(mine.songs, with: other.songs, key: \.videoId)
            songs += merged.added
            var playlist = mine
            playlist.songs = merged.list
            return playlist
        }
        guard result.added > 0 || songs > 0 else { return (0, 0) }
        all = result.list.map { playlist in
            guard !here.contains(playlist.id) else { return playlist }
            var fresh = playlist
            fresh.songs = PlaylistEditing.deduplicated(playlist.songs, key: \.videoId)
            fresh.coverFile = photos[playlist.id.uuidString].flatMap { storeCover($0, for: playlist.id) }
            return fresh
        }
        .sorted { $0.createdAt > $1.createdAt }
        save()
        return (result.added, songs)
    }

    /// Writes a photo from a backup; nil if it isn't a picture or can't be written.
    private func storeCover(_ data: Data, for id: UUID) -> String? {
        guard let image = UIImage(data: data) else { return nil }
        let file = "\(id.uuidString)-\(Int(Date().timeIntervalSince1970)).jpg"
        do {
            try FileManager.default.createDirectory(at: coversFolder, withIntermediateDirectories: true)
            try data.write(to: coversFolder.appending(path: file), options: .atomic)
        } catch {
            loadNote = "cover not saved: \(error.localizedDescription)"
            return nil
        }
        covers[id] = image
        return file
    }

    /// The picked photo, if the playlist has one.
    func coverImage(_ id: UUID) -> UIImage? { covers[id] }

    /// Debug "Clear all playlists" (after a confirm).
    func clearAll() {
        all = []
        covers = [:]
        try? FileManager.default.removeItem(at: coversFolder)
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
