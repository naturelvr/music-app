import Foundation
import Observation

/// Search as you type: waits 150 ms after the last keystroke (0.19.0, was 350), cancels the
/// request a newer query replaces, and keeps the last 30 queries in memory.
/// Two kinds: the Search tab asks for everything (`items`: songs, artists, albums, playlists in
/// YouTube's order, the top album's songs after it, videos at the end; a pasted YouTube link gives
/// what it leads to); the add-to-playlist sheet asks for songs only (`results`).
@MainActor
@Observable
final class SearchModel {
    enum Status: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    var query = "" {
        didSet { if query != oldValue { schedule() } }
    }
    /// Songs only (add-to-playlist sheet).
    private(set) var results: [Song] = []
    /// 0.19.0: the Search tab's mixed list.
    private(set) var items: [SearchItem] = []
    private(set) var status: Status = .idle

    private static let debounce: Duration = .milliseconds(SearchLogic.debounceMilliseconds)
    private static let minLength = 2
    private static let cacheSize = 30

    @ObservationIgnored private let backend: any SongSearch
    @ObservationIgnored private let catalog: (any CatalogSearch)?
    @ObservationIgnored private let metrics: Metrics
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var cache: [String: [Song]] = [:]
    @ObservationIgnored private var itemCache: [String: [SearchItem]] = [:]
    /// Least recently used first.
    @ObservationIgnored private var cacheOrder: [String] = []

    /// Songs only.
    init(backend: any SongSearch, metrics: Metrics) {
        self.backend = backend
        catalog = nil
        self.metrics = metrics
    }

    /// Everything (the Search tab).
    init(catalog: any SongSearch & CatalogSearch, metrics: Metrics) {
        backend = catalog
        self.catalog = catalog
        self.metrics = metrics
    }

    /// Nothing to show for a non-empty query (after loading).
    var isEmpty: Bool { catalog == nil ? results.isEmpty : items.isEmpty }

    func retry() {
        schedule(debounced: false)
    }

    private var normalizedQuery: String {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        // A pasted link (0.43.0): capitals matter in its ids.
        return catalog != nil && PastedLink(text) != nil ? text : text.lowercased()
    }

    private func schedule(debounced: Bool = true) {
        task?.cancel()
        let key = normalizedQuery
        guard key.count >= Self.minLength else {
            results = []
            items = []
            status = .idle
            return
        }
        if catalog == nil, let cached = cache[key] {
            touch(key)
            results = cached
            status = .loaded
            return
        }
        if catalog != nil, let cached = itemCache[key] {
            touch(key)
            items = cached
            status = .loaded
            return
        }
        // Old results stay on screen until the new ones arrive.
        status = .loading
        let backend = self.backend
        let catalog = self.catalog
        task = Task {
            if debounced {
                try? await Task.sleep(for: Self.debounce)
            }
            guard !Task.isCancelled else { return }
            do {
                if let catalog {
                    let result = try await catalog.searchAll(key)
                    guard !Task.isCancelled, key == self.normalizedQuery else { return }
                    // Empty results aren't cached, so a refusal can't stick to a query.
                    if !result.items.isEmpty { self.store(items: result.items, for: key) }
                    self.items = result.items
                    self.status = .loaded
                    self.metrics.recordSearch(query: key, timing: result.timing, count: result.items.count,
                                              detail: result.detail)
                } else {
                    let result = try await backend.search(key)
                    guard !Task.isCancelled, key == self.normalizedQuery else { return }
                    if !result.songs.isEmpty { self.store(result.songs, for: key) }
                    self.results = result.songs
                    self.status = .loaded
                    self.metrics.recordSearch(query: key, timing: result.timing, count: result.songs.count,
                                              detail: result.detail)
                }
            } catch {
                guard !Task.isCancelled, key == self.normalizedQuery else { return }
                if (error as? URLError)?.code == .cancelled { return }
                let detail = (error as? SearchError)?.detail ?? String(describing: error)
                self.metrics.recordSearchFailure(query: key, message: error.localizedDescription, detail: detail)
                self.status = .failed(error.localizedDescription)
                guard BrowseFailure.isOffline(error) else { return }
                LoadAgain.shared.whenOnline("search \(ObjectIdentifier(self))") { [self] in
                    guard case .failed = status, normalizedQuery == key else { return }
                    retry()
                }
            }
        }
    }

    private func store(_ songs: [Song], for key: String) {
        cache[key] = songs
        remember(key)
    }

    private func store(items: [SearchItem], for key: String) {
        itemCache[key] = items
        remember(key)
    }

    private func remember(_ key: String) {
        touch(key)
        if cacheOrder.count > Self.cacheSize {
            let old = cacheOrder.removeFirst()
            cache[old] = nil
            itemCache[old] = nil
        }
    }

    private func touch(_ key: String) {
        cacheOrder.removeAll { $0 == key }
        cacheOrder.append(key)
    }
}
