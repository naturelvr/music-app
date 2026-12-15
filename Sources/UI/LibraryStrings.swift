import Foundation

/// Every UI string of the Library tab and the shared profile button
/// (translations in `Resources/Localizable.xcstrings`).
enum LibraryStrings {
    static let title = String(localized: "library.title", defaultValue: "Your Library")
    static let searchLibrary = String(localized: "library.search", defaultValue: "Search library")
    static let newPlaylist = String(localized: "library.newPlaylist", defaultValue: "New playlist")
    static let recents = String(localized: "library.recents", defaultValue: "Recents")
    static let showGrid = String(localized: "library.showGrid", defaultValue: "Show as grid")
    static let showList = String(localized: "library.showList", defaultValue: "Show as list")
    static let likedSongs = String(localized: "library.likedSongs", defaultValue: "Liked songs")
    static let typePlaylist = String(localized: "library.typePlaylist", defaultValue: "Playlist")
    static let pinned = String(localized: "library.pinned", defaultValue: "Pinned")
    static let empty = String(localized: "library.empty", defaultValue: "Nothing in your library yet.")

    /// First letter of the user's name. There is no user name in the app yet.
    static let profileInitial = String(localized: "profile.initial", defaultValue: "N")
    static let profileLabel = String(localized: "profile.label", defaultValue: "Profile")
}
