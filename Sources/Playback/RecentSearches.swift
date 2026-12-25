import Foundation
import Observation

/// Songs played, and artists, albums and playlists opened (0.43.0), from the Search tab only (result
/// rows and recent-search rows), newest first, at most 20. What is already here keeps its place when
/// it is tapped again (0.34.1). Kept on the phone (`recent-searches.json` and its second copy in
/// Application Support, `SafeFile`). Separate from the play history: removing a song here leaves the
/// history and Liked songs alone (Nikola, 15 Dec).
@MainActor
@Observable
final class RecentSearches {
    static let maxCount = 20

    /// Newest first.
    private(set) var entries: [RecentSearch] = []
    @ObservationIgnored private let file = SafeFile<[RecentSearch]>(folder: .applicationSupportDirectory, name: "recent-searches")

    init() {
        load()
    }

    var loadNote: String { file.note }
    var isLoaded: Bool { !file.isWaiting }
    /// For the account (0.55.0).
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    /// The app came to the front: once more if the file couldn't be opened at launch.
    func loadIfWaiting() {
        if file.isWaiting { load() }
    }

    private func load() {
        guard let saved = file.load() else { return }
        entries = Array(saved.sorted { $0.playedAt > $1.playedAt }.prefix(Self.maxCount))
    }

    /// One per song (`SameSong`) or page, in the list's order.
    func groups(isLiked: (String) -> Bool) -> [SameSong.Group<RecentSearch>] {
        SameSong.groups(entries, key: \.key, isLiked: { isLiked($0.id) })
    }

    /// A song or video was tapped in Search: a new one goes to the top, others stay where they are.
    func add(_ song: Song, isLiked: (String) -> Bool, at date: Date = Date()) {
        add(RecentSearch(id: song.videoID, kind: song.isVideo ? .video : .song, title: song.title, artist: song.artist,
                         album: song.album, duration: song.duration, artworkURL: song.artworkURL,
                         isExplicit: song.isExplicit, playedAt: date), isLiked: isLiked)
    }

    /// An artist, album or playlist was opened from Search.
    func add(page: SearchItem, at date: Date = Date()) {
        guard let entry = RecentSearch(page: page, openedAt: date) else { return }
        add(entry, isLiked: { _ in false })
    }

    private func add(_ new: RecentSearch, isLiked: (String) -> Bool) {
        var entry = new
        switch SameSong.placement(of: entry, in: entries, key: \.key, isLiked: { isLiked($0.id) }) {
        case .keep:
            return
        case let .replace(index):
            // The date is the place: the list is sorted by it when it is loaded.
            entry.playedAt = entries[index].playedAt
            let key = entry.key
            entries[index] = entry
            entries = entries.enumerated().filter { $0.offset == index || $0.element.key != key }.map(\.element)
        case .top:
            entries.insert(entry, at: 0)
        }
        if entries.count > Self.maxCount {
            entries.removeLast(entries.count - Self.maxCount)
        }
        save()
    }

    /// The row's X: every copy of the song, or the page; this list only.
    func remove(_ ids: [String]) {
        entries.removeAll { ids.contains($0.id) }
        save()
    }

    /// From the account.
    func addMissing(_ saved: [RecentSearch]) {
        let all = RecentSearch.merged(entries, saved, most: Self.maxCount)
        guard all != entries else { return }
        entries = all
        save()
    }

    /// Signed out (0.54.0).
    func removeAll() {
        entries = []
        save()
    }

    private func save() {
        file.save(entries)
        onChange?()
    }
}

extension Song {
    /// A song or video of Recent searches.
    init(_ recent: RecentSearch) {
        self.init(videoID: recent.id, title: recent.title, artist: recent.artist, album: recent.album,
                  duration: recent.duration, artworkURL: recent.artworkURL, isExplicit: recent.isExplicit,
                  isVideo: recent.kind == .video)
    }
}
