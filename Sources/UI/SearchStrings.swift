import Foundation

/// Every UI string of the Search tab (translations in `Resources/Localizable.xcstrings`).
enum SearchStrings {
    static let placeholder = String(localized: "search.placeholder", defaultValue: "Search")
    static let clear = String(localized: "search.clear", defaultValue: "Clear text")
    /// Result type shown in each row's subtitle ("Song • Artist").
    static let typeSong = String(localized: "search.typeSong", defaultValue: "Song")
    static let explicitLetter = String(localized: "search.explicitLetter", defaultValue: "E")
    static let explicitLabel = String(localized: "search.explicit", defaultValue: "Explicit")
    static let separator = String(localized: "search.separator", defaultValue: "•")
    static let noResults = String(localized: "search.noResults", defaultValue: "No songs found")
    /// 0.19.0: Search shows more than songs.
    static let noResultsAll = String(localized: "search.noResultsAll", defaultValue: "No results found")
    static let retry = String(localized: "search.retry", defaultValue: "Retry")
    static let more = String(localized: "search.more", defaultValue: "More")
    static let like = String(localized: "search.like", defaultValue: "Add to Liked songs")
    static let recentTitle = String(localized: "search.recentTitle", defaultValue: "Recent searches")
    static let removeRecent = String(localized: "search.removeRecent", defaultValue: "Remove from recent searches")
    static let unlike = String(localized: "search.unlike", defaultValue: "Remove from Liked songs")
}
