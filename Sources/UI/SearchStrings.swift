import Foundation

/// Every UI string of the Search tab (English only).
enum SearchStrings {
    static let placeholder = String(localized: "search.placeholder", defaultValue: "Search")
    static let clear = String(localized: "search.clear", defaultValue: "Clear text")
    /// Result type shown in each row's subtitle ("Song • Artist").
    static let typeSong = String(localized: "search.typeSong", defaultValue: "Song")
    static let separator = String(localized: "search.separator", defaultValue: "•")
    /// 0.19.0: Search shows more than songs.
    static let noResultsAll = String(localized: "search.noResultsAll", defaultValue: "No results found")
    static let retry = String(localized: "search.retry", defaultValue: "Try again")
    static let like = String(localized: "search.like", defaultValue: "Add to Liked Songs")
    /// No recent searches yet (0.53.0).
    static let emptyTitle = String(localized: "search.emptyTitle", defaultValue: "Find something to play")
    static let emptyText = String(localized: "search.emptyText",
                                  defaultValue: "Songs, artists, albums and playlists. What you open from here is kept as a recent search.")
    static let recentTitle = String(localized: "search.recentTitle", defaultValue: "Recent searches")
    static let removeRecent = String(localized: "search.removeRecent", defaultValue: "Remove from recent searches")
    static let unlike = String(localized: "search.unlike", defaultValue: "Remove from Liked Songs")
    static let searching = String(localized: "search.searching", defaultValue: "Searching")
}
