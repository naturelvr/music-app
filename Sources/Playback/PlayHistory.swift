import Foundation
import Observation

/// The app's own play history, kept on the phone (JSON in Application Support).
/// A play counts when a song makes its first sound (failed songs don't count).
/// Feeds Home: Recently played (newest first) and Quick picks (most played).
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

    init() {
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appending(path: "play-history.json")
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = saved.sorted { $0.lastPlayed > $1.lastPlayed }
        }
    }

    /// Newest 10 distinct songs.
    var recentlyPlayed: [Song] {
        entries.prefix(HomeValues.RecentlyPlayed.maxItems).map(\.song)
    }

    /// The 6 most played songs; ties go to the more recent one.
    var quickPicks: [Song] {
        entries
            .sorted { $0.playCount != $1.playCount ? $0.playCount > $1.playCount : $0.lastPlayed > $1.lastPlayed }
            .prefix(HomeValues.QuickPicks.maxItems)
            .map(\.song)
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

    private func save() {
        let snapshot = entries
        let url = fileURL
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}
