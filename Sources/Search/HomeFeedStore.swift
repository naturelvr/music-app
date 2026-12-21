import Foundation
import Observation

/// Home's YouTube Music shelves (0.21.0). Kept on the phone (`HomeFeed.json` in Caches), so a
/// launch shows the last Home at once and refreshes behind it. YouTube sends Home in pieces:
/// the first answer has 3 shelves, the rest arrive as the list nears its end (`loadMore`).
@MainActor
@Observable
final class HomeFeedStore {
    enum Status: Equatable {
        /// Nothing shown yet, the first piece is on its way (grey shelves).
        case loading
        case ready
        /// Nothing to show; user-facing message (Retry).
        case failed(String)
    }

    private(set) var shelves: [HomeShelf] = []
    private(set) var status: Status = .loading
    /// A further piece is on its way (grey shelf at the end).
    private(set) var loadingMore = false
    var hasMore: Bool { continuation != nil }

    @ObservationIgnored private var continuation: String?
    @ObservationIgnored private var visitorData: String?
    @ObservationIgnored private var refreshing = false
    @ObservationIgnored private var lastRefresh: Date?
    @ObservationIgnored private let metrics: Metrics

    /// A Home older than this is fetched again when the app comes to the front.
    private static let staleAfter: TimeInterval = 3 * 60 * 60
    /// Also Settings > Storage (0.23.0): clearing it leaves the Home on screen; the next refresh
    /// saves it again.
    nonisolated static var cacheURL: URL { URL.cachesDirectory.appending(path: "HomeFeed.json") }

    private struct Cache: Codable {
        var saved: Date
        var shelves: [HomeShelf]
    }

    init(metrics: Metrics) {
        self.metrics = metrics
        if let data = try? Data(contentsOf: Self.cacheURL),
           let cache = try? JSONDecoder().decode(Cache.self, from: data), !cache.shelves.isEmpty {
            shelves = cache.shelves
            status = .ready
            note("cache: \(cache.shelves.count) shelves from \(cache.saved.formatted(date: .abbreviated, time: .shortened))")
        }
    }

    /// The app came to the front (and at launch).
    func refreshIfStale() {
        if let lastRefresh, Date().timeIntervalSince(lastRefresh) < Self.staleAfter { return }
        refresh()
    }

    /// Retry, or a stale Home. With nothing shown, the first piece shows as soon as it arrives;
    /// over a cached Home, every piece is fetched first and swapped in at once.
    func refresh() {
        guard !refreshing, !loadingMore else { return }
        refreshing = true
        let showsCache = !shelves.isEmpty
        if !showsCache { status = .loading }
        Task {
            defer { refreshing = false }
            do {
                var page = try await YTMusicBrowse.home()
                var fresh = page.shelves
                visitorData = page.visitorData
                lastRefresh = Date()
                if showsCache {
                    while let token = page.continuation {
                        page = try await YTMusicBrowse.homeMore(token, visitorData: visitorData)
                        fresh += page.shelves
                    }
                }
                guard !fresh.isEmpty else { throw BrowseParseError.unexpected(shape: "no shelves") }
                shelves = fresh
                continuation = page.continuation
                status = .ready
                save()
                note("refreshed: \(fresh.count) shelves" + (page.continuation == nil ? "" : ", more to come"))
            } catch {
                if shelves.isEmpty { status = .failed(BrowseFailure.message(error)) }
                note("refresh failed: \(BrowseFailure.detail(error))")
            }
        }
    }

    /// The next piece, when the list nears its end.
    func loadMore() {
        guard let token = continuation, !loadingMore, !refreshing else { return }
        loadingMore = true
        Task {
            defer { loadingMore = false }
            do {
                let page = try await YTMusicBrowse.homeMore(token, visitorData: visitorData)
                shelves += page.shelves
                continuation = page.continuation
                save()
                note("more: +\(page.shelves.count) shelves" + (page.continuation == nil ? ", end of Home" : ""))
            } catch {
                // The token stays: the next scroll to the end tries again.
                note("more failed: \(BrowseFailure.detail(error))")
            }
        }
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(Cache(saved: Date(), shelves: shelves))
            try data.write(to: Self.cacheURL, options: .atomic)
        } catch {
            note("cache not saved: \(error.localizedDescription)")
        }
    }

    private func note(_ line: String) {
        metrics.recordQueueEvent("Home: " + line)
    }
}
