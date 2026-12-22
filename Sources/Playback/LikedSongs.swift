import Foundation
import Observation

/// Liked songs, kept on the phone (`liked-songs.json` in Application Support), newest liked first.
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
    @ObservationIgnored private let fileURL: URL

    init() {
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appending(path: "liked-songs.json")
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = saved.sorted { $0.likedAt > $1.likedAt }
            ids = Set(entries.map(\.videoID))
        }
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

    private func save() {
        let snapshot = entries
        let url = fileURL
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}
