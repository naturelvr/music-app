import Foundation

/// Every UI string of the Home screen and the dock, in one place. English only.
enum HomeStrings {
    static let homeTitle = String(localized: "home.title", defaultValue: "Home")
    static let recentlyPlayed = String(localized: "home.recentlyPlayed", defaultValue: "Recently played")
    static let onRepeat = String(localized: "home.onRepeat", defaultValue: "On repeat")
    static let mixes = String(localized: "home.mixes", defaultValue: "Mixes")
    static let newReleases = String(localized: "home.newReleases", defaultValue: "New releases")

    /// No plays yet, nothing cached and Home couldn't load.
    static let loadFailed = String(localized: "home.loadFailed", defaultValue: "Couldn’t load Home")
    static let loadFailedDetail = String(localized: "home.loadFailedDetail",
                                         defaultValue: "Check your connection and try again.")
    static let retry = String(localized: "home.retry", defaultValue: "Try again")

    /// Nothing played and nobody followed yet (0.53.0).
    static let emptyTitle = String(localized: "home.emptyTitle", defaultValue: "Make Home yours")
    static let emptyText = String(localized: "home.emptyText",
                                  defaultValue: "Pick a few artists and get mixes made from them. Playing something works too.")
    static let emptyButton = String(localized: "home.emptyButton", defaultValue: "Pick artists")
    /// The picked artists' songs, until there is an On repeat.
    static let startWith = String(localized: "home.startWith", defaultValue: "Start with these")

    static let tabHome = String(localized: "tab.home", defaultValue: "Home")
    static let tabSearch = String(localized: "tab.search", defaultValue: "Search")
    /// 0.22.0 (2d): "Library" in the native tab bar, as in Apple Music (was "Your Library").
    static let tabLibrary = String(localized: "tab.library", defaultValue: "Library")

    static let play = String(localized: "dock.play", defaultValue: "Play")
    static let pause = String(localized: "dock.pause", defaultValue: "Pause")
    static let openPlayer = String(localized: "dock.openPlayer", defaultValue: "Open Now Playing")
    static let next = String(localized: "dock.next", defaultValue: "Next song")
}
