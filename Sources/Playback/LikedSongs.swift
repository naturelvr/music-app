import Foundation
import Observation

/// Liked songs, kept on the phone (`liked-songs.json` and its second copy in Application Support,
/// `SafeFile`), newest liked first.
/// One store for every like button (Search rows, Now Playing), so they always agree.
/// Library shows it as the pinned "Liked songs" playlist.
@MainActor
@Observable
final class LikedSongs {
    struct Entry: Codable, Equatable {
        let videoID: String
        var title: String
        var artist: String
        var album: String?
        var duration: String?
        var artworkURL: URL?
        var isExplicit: Bool
        var likedAt: Date

        var song: Song {
            Song(videoID: videoID, title: title, artist: artist, album: album, duration: duration,
                 artworkURL: artworkURL, isExplicit: isExplicit)
        }
    }

    /// Newest liked first.
    private(set) var entries: [Entry] = []
    @ObservationIgnored private var ids: Set<String> = []
    @ObservationIgnored private let file = SafeFile<[Entry]>(folder: .applicationSupportDirectory, name: "liked-songs")
    /// After every change: it is saved to the account (0.54.0).
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    init() {
        load()
    }

    var loadNote: String { file.note }

    /// False while the file can't be opened yet (`SafeFile`).
    var isLoaded: Bool { !file.isWaiting }

    /// The app came to the front: once more if the file couldn't be opened at launch.
    func loadIfWaiting() {
        if file.isWaiting { load() }
    }

    private func load() {
        guard let saved = file.load() else { return }
        entries = saved.sorted { $0.likedAt > $1.likedAt }
        ids = Set(entries.map(\.videoID))
    }

    var songs: [Song] { entries.map(\.song) }
    var isEmpty: Bool { entries.isEmpty }
    /// When the newest like happened (for the Library "Recents" order).
    var lastChange: Date? { entries.first?.likedAt }

    func isLiked(_ videoID: String) -> Bool {
        // Read `entries` so SwiftUI tracks the change; `ids` is the fast lookup.
        _ = entries.count
        return ids.contains(videoID)
    }

    func toggle(_ song: Song, at date: Date = Date()) {
        if ids.contains(song.videoID) {
            entries.removeAll { $0.videoID == song.videoID }
            ids.remove(song.videoID)
        } else {
            let entry = Entry(videoID: song.videoID, title: song.title, artist: song.artist, album: song.album,
                              duration: song.duration, artworkURL: song.artworkURL, isExplicit: song.isExplicit,
                              likedAt: date)
            entries.insert(entry, at: 0)
            ids.insert(song.videoID)
        }
        save()
    }

    /// Backup import (0.27.0): the likes that are missing. Returns how many.
    func addMissing(_ backup: [Entry]) -> Int {
        let result = BackupMerge.merged(entries, with: backup, key: \.videoID)
        guard result.added > 0 else { return 0 }
        entries = result.list.sorted { $0.likedAt > $1.likedAt }
        ids = Set(entries.map(\.videoID))
        save()
        return result.added
    }

    var isNew: Bool { file.isNew }
    func written() async { await file.written() }

    /// From another device (0.58.0): the list as it is now.
    func replace(_ all: [Entry]) {
        entries = all
        ids = Set(all.map(\.videoID))
        save()
    }

    /// Import (0.49.0): the missing ones, in their order. Without a date they come under the likes that are
    /// here, or, `besideOthers`, after the song before them in `songs`. Returns how many.
    func addImported(_ songs: [(song: Song, likedAt: Date?)], besideOthers: Bool, now: Date = Date()) -> Int {
        let dates = Dictionary(entries.map { ($0.videoID, $0.likedAt) }, uniquingKeysWith: { first, _ in first })
        var last = min(entries.last?.likedAt ?? now, now)
        var fresh: [Entry] = []
        for (song, likedAt) in songs {
            if let known = dates[song.videoID] {
                if besideOthers { last = known }
                continue
            }
            let date = min(likedAt ?? last.addingTimeInterval(-0.001), now)
            if likedAt == nil { last = date }
            fresh.append(Entry(videoID: song.videoID, title: song.title, artist: song.artist, album: song.album,
                               duration: song.duration, artworkURL: song.artworkURL, isExplicit: song.isExplicit,
                               likedAt: date))
        }
        return addMissing(fresh)
    }

    /// Signed out (0.54.0).
    func removeAll() {
        entries = []
        ids = []
        save()
    }

    private func save() {
        file.save(entries)
        onChange?()
    }
}
