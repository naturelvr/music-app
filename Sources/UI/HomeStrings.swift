import Foundation

/// Every UI string of the Home screen and the dock, in one place so they can be translated.
/// The English text is the default value; translations go into `Resources/Localizable.xcstrings`
/// (Macedonian comes later, wording by Nikola).
enum HomeStrings {
    static let homeTitle = String(localized: "home.title", defaultValue: "Home")
    /// First letter of the user's name. There is no user name in the app yet.
    static let profileInitial = String(localized: "home.profileInitial", defaultValue: "N")
    static let profileLabel = String(localized: "home.profile", defaultValue: "Profile")

    static let recentlyPlayed = String(localized: "home.recentlyPlayed", defaultValue: "Recently played")
    static let quickPicks = String(localized: "home.quickPicks", defaultValue: "Quick picks")
    static let yourPlaylists = String(localized: "home.yourPlaylists", defaultValue: "Your playlists")
    static let empty = String(localized: "home.empty", defaultValue: "Play something and it will show up here")

    static func playlistSubtitle(songs: Int) -> String {
        // Key is the English text with %lld (interpolated keys can't have a separate default).
        String(localized: "Playlist · \(songs) songs")
    }

    static let tabHome = String(localized: "tab.home", defaultValue: "Home")
    static let tabSearch = String(localized: "tab.search", defaultValue: "Search")
    static let tabLibrary = String(localized: "tab.library", defaultValue: "Your Library")

    static let play = String(localized: "dock.play", defaultValue: "Play")
    static let pause = String(localized: "dock.pause", defaultValue: "Pause")
    static let openPlayer = String(localized: "dock.openPlayer", defaultValue: "Open Now Playing")
}
