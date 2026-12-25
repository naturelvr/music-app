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
        CollageSelection.make(covers: songs.lazy.map { $0.thumbnailURL?.absoluteString })
    }

    func contains(_ videoID: String) -> Bool {
        songs.contains { $0.videoId == videoID }
    }
}

/// My playlists, kept on the phone: `playlists.json` and its second copy in Application Support
/// (same folder as the other stores; Nikola, 17 Dec), loaded at launch, written after every change
/// (`SafeFile`). Liked songs stay in their own store (`LikedSongs`).
@MainActor
@Observable
final class Playlists {
    /// Newest created first.
    private(set) var all: [Playlist] = []
    /// Debug: what happened at load (`SafeFile.note`), or the last cover that wasn't saved.
    private(set) var loadNote = ""

    @ObservationIgnored private let listFile = SafeFile<[Playlist]>(folder: .applicationSupportDirectory, name: "playlists")
    @ObservationIgnored private let coversFolder = URL.applicationSupportDirectory.appending(path: "PlaylistCovers")
    /// Picked covers that are there. `CoverArt` reads each one when it is seen, in the size it is seen in (0.52.0).
    private var covers: [UUID: URL] = [:]
    /// After every change: it is saved to the account (0.54.0).
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    init() {
        load()
    }

    /// False while the file can't be opened yet (`SafeFile`).
    var isLoaded: Bool { !listFile.isWaiting }

    /// The app came to the front: once more if the file couldn't be opened at launch.
    func loadIfWaiting() {
        if listFile.isWaiting { load() }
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
                covers[id] = url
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

    // MARK: Import (0.49.0)

    struct Imported {
        var name: String
        /// In the playlist's order.
        var songs: [Song]
        /// It was added before; nil: the playlist with this name, or a new one.
        var playlistID: UUID?
    }

    /// Adds what is missing: a playlist with the same name only gets the songs it lacks, each after the song
    /// before it in `songs`. Lists without songs make no playlist. Written once.
    func addImported(_ lists: [Imported], at date: Date = Date()) -> (ids: [UUID?], songs: Int) {
        var used: Set<UUID> = []
        var fresh: [Playlist] = []
        var count = 0
        let ids = lists.enumerated().map { place, list -> UUID? in
            guard !list.songs.isEmpty else { return list.playlistID }
            let name = PlaylistNaming.finalName(typed: list.name, existing: names)
            let known = all.firstIndex { $0.id == list.playlistID }
                ?? all.firstIndex { $0.name == name && !used.contains($0.id) }
            let songs = list.songs.map { PlaylistSong(song: $0, addedAt: date) }
            if let known {
                let old = all[known].songs
                let byID = Dictionary((old + songs).map { ($0.videoId, $0) }, uniquingKeysWith: { first, _ in first })
                let order = songs.map(\.videoId)
                let merged = ImportJob.merged(order, order: order, into: old.map(\.videoId))
                count += merged.count - old.count
                if merged.count > old.count { all[known].songs = merged.compactMap { byID[$0] } }
                used.insert(all[known].id)
                return all[known].id
            }
            // The first of the file stands on top in Library, which shows the newest first.
            let playlist = Playlist(id: UUID(), name: name, createdAt: date.addingTimeInterval(Double(place) * -0.001),
                                    songs: PlaylistEditing.deduplicated(songs, key: \.videoId), description: nil, coverFile: nil)
            count += playlist.songs.count
            fresh.append(playlist)
            return playlist.id
        }
        if count > 0 {
            all = (all + fresh).sorted { $0.createdAt > $1.createdAt }
            save()
        }
        return (ids, count)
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

    var isNew: Bool { listFile.isNew }
    func written() async { await listFile.written() }

    /// From another device (0.58.0): these are now like this, and those are deleted. `photos`: the picked photos that
    /// changed. Returns the playlists whose photo is here now.
    func take(_ changed: [Playlist], deleted: Set<UUID>, photos: [UUID: Data], photosGone: Set<UUID>) -> Set<UUID> {
        var list = all.filter { !deleted.contains($0.id) }
        var old = all.filter { deleted.contains($0.id) }.compactMap(\.coverFile)
        for playlist in changed {
            var new = playlist
            // The photo is a part of its own.
            new.coverFile = all.first { $0.id == playlist.id }?.coverFile
            if let index = list.firstIndex(where: { $0.id == playlist.id }) { list[index] = new } else { list.append(new) }
        }
        var stored: Set<UUID> = []
        for index in list.indices {
            let id = list[index].id, before = list[index].coverFile
            if let photo = photos[id] {
                guard let file = storeCover(photo, for: id) else { continue }
                list[index].coverFile = file
                stored.insert(id)
            } else if photosGone.contains(id) {
                list[index].coverFile = nil
                covers[id] = nil
            } else {
                continue
            }
            if let before { old.append(before) }
        }
        for id in deleted { covers[id] = nil }
        all = list.sorted { $0.createdAt > $1.createdAt }
        save()
        let kept = Set(all.compactMap(\.coverFile))
        for file in old where !kept.contains(file) { try? FileManager.default.removeItem(at: coversFolder.appending(path: file)) }
        return stored
    }

    /// Writes a photo from a backup or another device; nil if it isn't a picture or can't be written.
    private func storeCover(_ data: Data, for id: UUID) -> String? {
        guard UIImage(data: data) != nil else { return nil }
        // A new name each time: pictures are kept in memory by their address.
        let file = "\(id.uuidString)-\(Int(Date().timeIntervalSince1970 * 1000)).jpg"
        let url = coversFolder.appending(path: file)
        do {
            try FileManager.default.createDirectory(at: coversFolder, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            loadNote = "cover not saved: \(error.localizedDescription)"
            return nil
        }
        covers[id] = url
        return file
    }

    /// The picked photo, if the playlist has one.
    func coverURL(_ id: UUID) -> URL? { covers[id] }

    /// Signed out (0.54.0), and debug "Clear all playlists" (after a confirm).
    func clearAll() {
        all = []
        covers = [:]
        try? FileManager.default.removeItem(at: coversFolder)
        save()
    }

    // MARK: File

    private func load() {
        let list = listFile.load()
        loadNote = listFile.note
        guard var saved = list else { return }
        for i in saved.indices {
            saved[i].songs = PlaylistEditing.deduplicated(saved[i].songs, key: \.videoId)
        }
        all = saved.sorted { $0.createdAt > $1.createdAt }
        for playlist in all {
            guard let url = playlist.coverFile.map({ coversFolder.appending(path: $0) }),
                  FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { continue }
            covers[playlist.id] = url
        }
    }

    private func save() {
        listFile.save(all)
        onChange?()
    }
}
