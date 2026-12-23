import Foundation
import Observation

/// Home's New releases (0.34.0): the one shelf Home still takes from YouTube Music's feed. Kept on
/// the phone (`HomeFeed.json` in Caches), so a launch shows the last ones at once and refreshes
/// behind them. YouTube sends the feed in pieces; they are read until the shelf is found.
@MainActor
@Observable
final class HomeFeedStore {
    enum Status: Equatable {
        /// Nothing to show yet, the feed is on its way (grey covers).
        case loading
        case ready
        /// Nothing to show; user-facing message (Retry).
        case failed(String)
    }

    private(set) var releases: [HomeCard] = []
    private(set) var status: Status = .loading

    @ObservationIgnored private var refreshing = false
    @ObservationIgnored private var lastRefresh: Date?
    @ObservationIgnored private let metrics: Metrics

    /// Releases older than this are fetched again when the app comes to the front.
    private static let staleAfter: TimeInterval = 3 * 60 * 60
    /// More pieces than YouTube sends (4 on 22 Dec 2026).
    private static let mostPieces = 8
    /// Also Settings > Storage (0.23.0): clearing it leaves the Home on screen; the next refresh
    /// saves it again.
    nonisolated static var cacheURL: URL { URL.cachesDirectory.appending(path: "HomeFeed.json") }

    private struct Cache: Codable {
        var saved: Date
        var releases: [HomeCard]
    }

    init(metrics: Metrics) {
        self.metrics = metrics
        if let data = try? Data(contentsOf: Self.cacheURL),
           let cache = try? JSONDecoder().decode(Cache.self, from: data), !cache.releases.isEmpty {
            releases = cache.releases
            status = .ready
            note("cache: \(cache.releases.count) new releases from \(cache.saved.formatted(date: .abbreviated, time: .shortened))")
        }
    }

    /// The app came to the front (and at launch).
    func refreshIfStale() {
        if let lastRefresh, Date().timeIntervalSince(lastRefresh) < Self.staleAfter { return }
        refresh()
    }

    /// Retry, or stale releases. The old ones stay until the new ones are here.
    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        if releases.isEmpty { status = .loading }
        Task {
            defer { refreshing = false }
            do {
                let fresh = try await Self.fetchReleases()
                releases = fresh
                lastRefresh = Date()
                status = .ready
                save()
                note("refreshed: \(fresh.count) new releases")
            } catch {
                if releases.isEmpty { status = .failed(BrowseFailure.message(error)) }
                if BrowseFailure.isOffline(error) {
                    LoadAgain.shared.whenOnline("home") { [weak self] in self?.refresh() }
                }
                note("refresh failed: \(BrowseFailure.detail(error))")
            }
        }
    }

    private static func fetchReleases() async throws -> [HomeCard] {
        var page = try await YTMusicBrowse.home()
        let visitorData = page.visitorData
        for _ in 0 ..< mostPieces {
            if let found = HomeLayout.newReleases(in: page.shelves) { return found }
            guard let token = page.continuation else { break }
            page = try await YTMusicBrowse.homeMore(token, visitorData: visitorData)
        }
        throw BrowseParseError.unexpected(shape: "no new releases")
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(Cache(saved: Date(), releases: releases))
            try data.write(to: Self.cacheURL, options: .atomic)
        } catch {
            note("cache not saved: \(error.localizedDescription)")
        }
    }

    private func note(_ line: String) {
        metrics.recordQueueEvent("Home: " + line)
    }
}
