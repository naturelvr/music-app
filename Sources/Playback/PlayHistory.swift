import Foundation
import Observation

/// The app's own play history, kept on the phone (JSON in Application Support).
/// A play counts when a song makes its first sound (failed songs don't count).
/// Shown in the debug screen's Recently played (0.21.0; was Home's Recently played and Quick picks).
@MainActor
@Observable
final class PlayHistory {
    struct Entry: Codable, Equatable {
        let videoID: String
        var title: String
        var artist: String
        var album: String?
        var duration: String?
        var artworkURL: URL?
        var playCount: Int
        var lastPlayed: Date

        var song: Song {
            Song(videoID: videoID, title: title, artist: artist, album: album, duration: duration, artworkURL: artworkURL)
        }
    }

    /// Newest first.
    private(set) var entries: [Entry] = []

    @ObservationIgnored private let fileURL: URL
    /// Every play with the seconds heard, for future analytics (0.23.0). Written by `Player`.
    let log = PlayLog()

    init() {
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appending(path: "play-history.json")
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = saved.sorted { $0.lastPlayed > $1.lastPlayed }
        }
    }

    func record(_ song: Song, at date: Date = Date()) {
        var entry: Entry
        if let index = entries.firstIndex(where: { $0.videoID == song.videoID }) {
            entry = entries.remove(at: index)
            entry.title = song.title
            entry.artist = song.artist
            entry.album = song.album ?? entry.album
            entry.duration = song.duration ?? entry.duration
            entry.artworkURL = song.artworkURL ?? entry.artworkURL
            entry.playCount += 1
            entry.lastPlayed = date
        } else {
            entry = Entry(videoID: song.videoID, title: song.title, artist: song.artist, album: song.album,
                          duration: song.duration, artworkURL: song.artworkURL, playCount: 1, lastPlayed: date)
        }
        entries.insert(entry, at: 0)
        if entries.count > HomeValues.History.maxStoredSongs {
            entries.removeLast(entries.count - HomeValues.History.maxStoredSongs)
        }
        save()
    }

    /// Backup import (0.27.0): missing songs, and the higher play count and later date for songs
    /// in both (so importing twice doesn't count plays twice). Returns how many songs were added.
    func addMissing(_ backup: [Entry]) -> Int {
        let result = BackupMerge.merged(entries, with: backup, key: \.videoID) { mine, other in
            var entry = mine
            entry.playCount = max(mine.playCount, other.playCount)
            entry.lastPlayed = max(mine.lastPlayed, other.lastPlayed)
            return entry
        }
        let list = Array(result.list.sorted { $0.lastPlayed > $1.lastPlayed }.prefix(HomeValues.History.maxStoredSongs))
        guard list != entries else { return 0 }
        let before = Set(entries.map(\.videoID))
        entries = list
        save()
        return list.filter { !before.contains($0.videoID) }.count
    }

    private func save() {
        let snapshot = entries
        let url = fileURL
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}
