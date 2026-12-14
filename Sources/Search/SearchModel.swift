import Foundation
import Observation

/// Search as you type: waits 350 ms after the last keystroke, cancels the
/// request a newer query replaces, and keeps the last 30 queries in memory.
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
    private(set) var results: [Song] = []
    private(set) var status: Status = .idle

    private static let debounce: Duration = .milliseconds(350)
    private static let minLength = 2
    private static let cacheSize = 30

    @ObservationIgnored private let backend: any SongSearch
    @ObservationIgnored private let metrics: Metrics
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var cache: [String: [Song]] = [:]
    /// Least recently used first.
    @ObservationIgnored private var cacheOrder: [String] = []

    init(backend: any SongSearch, metrics: Metrics) {
        self.backend = backend
        self.metrics = metrics
    }

    func retry() {
        schedule(debounced: false)
    }

    private var normalizedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func schedule(debounced: Bool = true) {
        task?.cancel()
        let key = normalizedQuery
        guard key.count >= Self.minLength else {
            results = []
            status = .idle
            return
        }
        if let cached = cache[key] {
            touch(key)
            results = cached
            status = .loaded
            return
        }
        // Old results stay on screen until the new ones arrive.
        status = .loading
        let backend = self.backend
        task = Task {
            if debounced {
                try? await Task.sleep(for: Self.debounce)
            }
            guard !Task.isCancelled else { return }
            do {
                let result = try await backend.search(key)
                guard !Task.isCancelled, key == self.normalizedQuery else { return }
                // Empty results aren't cached, so a refusal can't stick to a query.
                if !result.songs.isEmpty { self.store(result.songs, for: key) }
                self.results = result.songs
                self.status = .loaded
                self.metrics.recordSearch(query: key, timing: result.timing, count: result.songs.count, detail: result.detail)
            } catch {
                guard !Task.isCancelled, key == self.normalizedQuery else { return }
                if (error as? URLError)?.code == .cancelled { return }
                let detail = (error as? SearchError)?.detail ?? String(describing: error)
                self.metrics.recordSearchFailure(query: key, message: error.localizedDescription, detail: detail)
                self.status = .failed(error.localizedDescription)
            }
        }
    }

    private func store(_ songs: [Song], for key: String) {
        cache[key] = songs
        touch(key)
        if cacheOrder.count > Self.cacheSize {
            cache[cacheOrder.removeFirst()] = nil
        }
    }

    private func touch(_ key: String) {
        cacheOrder.removeAll { $0 == key }
        cacheOrder.append(key)
    }
}
