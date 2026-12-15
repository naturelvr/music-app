import Foundation
import Observation

/// Songs played from the Search tab only (result rows and recent-search rows), newest first,
/// no duplicates (replaying moves a song to the top), at most 20. Kept on the phone
/// (`recent-searches.json` in Application Support). Separate from the play history:
/// removing a song here leaves the history and Liked songs alone (Nikola, 15 Dec).
@MainActor
@Observable
final class RecentSearches {
    struct Entry: Codable, Equatable {
        let videoID: String
        var title: String
        var artist: String
        var album: String?
        var duration: String?
        var artworkURL: URL?
        var isExplicit: Bool
        var playedAt: Date

        var song: Song {
            Song(videoID: videoID, title: title, artist: artist, album: album, duration: duration,
                 artworkURL: artworkURL, isExplicit: isExplicit)
        }
    }

    static let maxSongs = 20

    /// Newest first.
    private(set) var entries: [Entry] = []
    @ObservationIgnored private let fileURL: URL

    init() {
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appending(path: "recent-searches.json")
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = Array(saved.sorted { $0.playedAt > $1.playedAt }.prefix(Self.maxSongs))
        }
    }

    var songs: [Song] { entries.map(\.song) }

    /// Called when a song is tapped in Search; it moves to the top.
    func add(_ song: Song, at date: Date = Date()) {
        entries.removeAll { $0.videoID == song.videoID }
        let entry = Entry(videoID: song.videoID, title: song.title, artist: song.artist, album: song.album,
                          duration: song.duration, artworkURL: song.artworkURL, isExplicit: song.isExplicit,
                          playedAt: date)
        entries.insert(entry, at: 0)
        if entries.count > Self.maxSongs {
            entries.removeLast(entries.count - Self.maxSongs)
        }
        save()
    }

    /// The row's X: this list only.
    func remove(_ videoID: String) {
        entries.removeAll { $0.videoID == videoID }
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
