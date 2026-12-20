import Foundation

/// Page rules of the artist and Releases pages (0.18.0, approved demo `design/phase5/ArtistDemo.html`).
/// Pure; tested on Ubuntu.
enum ArtistLogic {
    /// Popular: 5 rows, "Show more" shows 10.
    static let popularShort = 5
    static let popularLong = 10
    /// Popular releases: 4 rows.
    static let popularReleaseCount = 4

    /// The newest release (albums and singles together). Same year: the single (YouTube Music
    /// lists both newest first and gives years only; new singles usually come before an album).
    static func latest(albums: [BrowseRelease], singles: [BrowseRelease]) -> BrowseRelease? {
        let album = albums.first
        let single = singles.first
        switch (album, single) {
        case let (album?, single?):
            return (album.year ?? 0) > (single.year ?? 0) ? album : single
        case let (album?, nil):
            return album
        case let (nil, single?):
            return single
        case (nil, nil):
            return nil
        }
    }

    /// "Popular releases" (as in the reference video): the latest release first, then the albums
    /// newest first, then singles and EPs if there are fewer than `count` albums.
    static func popularReleases(albums: [BrowseRelease], singles: [BrowseRelease],
                                count: Int = popularReleaseCount) -> [BrowseRelease] {
        guard let latest = latest(albums: albums, singles: singles) else { return [] }
        var shown = [latest]
        for release in sortedNewestFirst(albums) + sortedNewestFirst(singles) where shown.count < count {
            if !shown.contains(where: { $0.id == release.id }) { shown.append(release) }
        }
        return shown
    }

    /// Newest year first; same year keeps YouTube Music's order. No year goes last.
    static func sortedNewestFirst(_ releases: [BrowseRelease]) -> [BrowseRelease] {
        releases.enumerated()
            .sorted { a, b in
                let ya = a.element.year ?? Int.min
                let yb = b.element.year ?? Int.min
                return ya != yb ? ya > yb : a.offset < b.offset
            }
            .map(\.element)
    }

    /// Releases page chips. `nil` = both sections (and "Latest release" on top).
    enum ReleaseFilter: Hashable, CaseIterable, Sendable {
        case albums
        case singles
    }

    /// Tapping the selected chip clears it; tapping another selects it.
    static func toggled(_ current: ReleaseFilter?, tapped: ReleaseFilter) -> ReleaseFilter? {
        current == tapped ? nil : tapped
    }

    /// Whether a song's artist text names this artist: the whole text, or one of its parts split
    /// at ", ", " & ", " x ", " feat. ", " ft. ", " and " (case and accents ignored).
    static func credits(_ artistText: String, artist name: String) -> Bool {
        let wanted = fold(name)
        guard !wanted.isEmpty else { return false }
        let whole = fold(artistText)
        if whole == wanted { return true }
        var parts = [whole]
        for separator in [", ", " & ", " x ", " feat. ", " ft. ", " and ", " with "] {
            parts = parts.flatMap { $0.components(separatedBy: separator) }
        }
        return parts.contains { $0.trimmingCharacters(in: .whitespaces) == wanted }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .lowercased()
            .trimmingCharacters(in: .whitespaces)
    }

    /// Seconds from "3:34" / "1:02:03"; nil if it isn't a duration.
    static func seconds(_ duration: String?) -> Int? {
        guard let duration, !duration.isEmpty else { return nil }
        let parts = duration.split(separator: ":").map { Int($0) }
        guard !parts.contains(where: { $0 == nil }) else { return nil }
        return parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
    }

    /// Total of the durations that can be read.
    static func totalSeconds(_ durations: [String?]) -> Int {
        durations.compactMap(seconds).reduce(0, +)
    }
}
