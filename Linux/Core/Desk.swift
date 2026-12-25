import Foundation

/// Search, and what was opened last from it.
@MainActor
final class Desk {
    private let host: Host
    private let book: SongBook
    private let file: URL

    nonisolated init(host: Host, book: SongBook, folder: URL) {
        self.host = host
        self.book = book
        file = folder.appending(path: "recent.json")
    }

    // MARK: Search

    private static let fewestLetters = 2
    private var searching: Task<Void, Never>?
    private var found: [SearchItem] = []
    /// What the list shows or waits for. Empty after a failure, so Try again asks again.
    private var query = ""

    func search(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query != self.query else { return }
        self.query = query
        searching?.cancel()
        guard query.count >= Self.fewestLetters else { return host.send(["type": "results", "query": "", "items": [Any]()]) }
        host.send(["type": "searching"])
        searching = Task {
            try? await Task.sleep(for: .milliseconds(SearchLogic.debounceMilliseconds))
            guard !Task.isCancelled else { return }
            do {
                let result = try await YTMusicSearch().searchAll(query)
                guard !Task.isCancelled else { return }
                Log.write(String(format: "search: %d rows, %.0f ms, %@", result.items.count, result.timing.networkMs, result.detail))
                found = result.items
                host.send(["type": "results", "query": query, "items": found.map(row)])
            } catch {
                guard !Task.isCancelled else { return }
                Log.write("search: \((error as? SearchError)?.detail ?? "\(error)")")
                self.query = ""
                host.send(["type": "searchFailed", "text": Self.text(of: error)])
            }
        }
    }

    private static func text(of error: any Error) -> String {
        switch error as? SearchError {
        case .offline: "No connection. Check your internet and try again."
        case .refused: "YouTube refused the search. Try another VPN server."
        default: "The search didn’t work."
        }
    }

    /// The second line says what it is.
    private func row(_ item: SearchItem) -> [String: Any] {
        func page(_ kind: String, _ id: String, _ title: String, _ line: String, _ cover: String?, isExplicit: Bool = false) -> [String: Any] {
            book.keep(item)
            return ["kind": kind, "id": id, "title": title, "line": line, "covers": book.covers(cover, width: 48), "explicit": isExplicit, "length": ""]
        }
        switch item {
        case let .song(track):
            return book.row(Song(track))
        case let .artist(artist):
            return page("artist", artist.id, artist.name, "Artist", artist.photoURL)
        case let .album(album):
            let parts = [album.release.kind.text, album.artist].filter { !$0.isEmpty }
            return page("album", album.release.id, album.release.title, parts.joined(separator: " • "), album.release.artworkURL, isExplicit: album.isExplicit)
        case let .playlist(playlist):
            return page("playlist", playlist.id, playlist.title, "Playlist", playlist.artworkURL)
        }
    }

    // MARK: Opened last, newest first

    private static let most = 20
    private var recents: [RecentSearch] = []

    func start() {
        recents = (try? JSONDecoder().decode([RecentSearch].self, from: Data(contentsOf: file))) ?? []
        sendRecents()
    }

    /// A row of Search or of this list was opened.
    func opened(_ kind: String, _ id: String) {
        var entry = recents.first { $0.id == id }
        if kind == "song" {
            entry = book[id].map { song in
                RecentSearch(id: id, kind: song.isVideo ? .video : .song, title: song.title, artist: song.artist, album: song.album,
                             duration: song.duration, artworkURL: song.artworkURL, isExplicit: song.isExplicit, playedAt: .now)
            } ?? entry
        } else if let item = found.first(where: { $0.key == kind + ":" + id }) {
            entry = RecentSearch(page: item, openedAt: .now) ?? entry
        }
        guard var entry else { return }
        entry.playedAt = .now
        recents.removeAll { $0.id == id || $0.key == entry.key }
        recents.insert(entry, at: 0)
        recents = Array(recents.prefix(Self.most))
        save()
    }

    func forget(_ id: String) {
        recents.removeAll { $0.id == id }
        save()
    }

    func forgetAll() {
        recents = []
        save()
    }

    /// Something was opened or taken out here: it goes to the account.
    var onEdit: ([RecentSearch]) -> Void = { _ in }

    /// The account's list, also changed on other devices.
    func take(_ new: [RecentSearch]) {
        let new = Array(new.sorted { $0.playedAt > $1.playedAt }.prefix(Self.most))
        guard new != recents else { return }
        recents = new
        store()
    }

    /// Signed out.
    func clear() {
        recents = []
        store()
    }

    private func save() {
        store()
        onEdit(recents)
    }

    private func store() {
        try? JSONEncoder().encode(recents).write(to: file, options: .atomic)
        sendRecents()
    }

    private func sendRecents() {
        host.send(["type": "recents", "items": recents.map { entry in
            if let page = entry.page { return row(page) }
            return book.row(Song(videoID: entry.id, title: entry.title, artist: entry.artist, album: entry.album, duration: entry.duration,
                                 artworkURL: entry.artworkURL, isExplicit: entry.isExplicit, isVideo: entry.kind == .video))
        }])
    }
}
