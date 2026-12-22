import Foundation
import Observation

/// Songs played from the Search tab only (result rows and recent-search rows), newest first, at
/// most 20. A song already here keeps its place when it is played again (0.34.1). Kept on the phone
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

    /// One per song (`SameSong`), in the list's order.
    func groups(isLiked: (String) -> Bool) -> [SameSong.Group<Entry>] {
        SameSong.groups(entries, key: Self.key, isLiked: { isLiked($0.videoID) })
    }

    private nonisolated static func key(_ entry: Entry) -> String {
        SameSong.key(title: entry.title, artist: entry.artist, album: entry.album)
    }

    /// Called when a song is tapped in Search: a new one goes to the top, others stay where they are.
    func add(_ song: Song, isLiked: (String) -> Bool, at date: Date = Date()) {
        var entry = Entry(videoID: song.videoID, title: song.title, artist: song.artist, album: song.album,
                          duration: song.duration, artworkURL: song.artworkURL, isExplicit: song.isExplicit,
                          playedAt: date)
        switch SameSong.placement(of: entry, in: entries, key: Self.key, isLiked: { isLiked($0.videoID) }) {
        case .keep:
            return
        case let .replace(index):
            // The date is the place: the list is sorted by it when it is loaded.
            entry.playedAt = entries[index].playedAt
            let key = Self.key(entry)
            entries[index] = entry
            entries = entries.enumerated().filter { $0.offset == index || Self.key($0.element) != key }.map(\.element)
        case .top:
            entries.insert(entry, at: 0)
        }
        if entries.count > Self.maxSongs {
            entries.removeLast(entries.count - Self.maxSongs)
        }
        save()
    }

    /// The row's X: every copy of the song, this list only.
    func remove(_ videoIDs: [String]) {
        entries.removeAll { videoIDs.contains($0.videoID) }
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
