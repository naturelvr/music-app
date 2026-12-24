import Foundation

/// Every UI string of the Library tab and the shared profile button
/// (English only).
enum LibraryStrings {
    static let title = String(localized: "library.title", defaultValue: "Your Library")
    static let newPlaylist = String(localized: "library.newPlaylist", defaultValue: "New playlist")
    /// VoiceOver's name of the button with the two choices below and the order.
    static let options = String(localized: "library.options", defaultValue: "View and sort")
    static let list = String(localized: "library.list", defaultValue: "List")
    static let grid = String(localized: "library.grid", defaultValue: "Grid")
    static let likedSongs = String(localized: "library.likedSongs", defaultValue: "Liked Songs")
    static let typePlaylist = String(localized: "library.typePlaylist", defaultValue: "Playlist")
    /// The empty page (0.53.0).
    static let emptyTitle = String(localized: "library.emptyTitle", defaultValue: "Nothing saved yet")
    static let emptyText = String(localized: "library.emptyText",
                                  defaultValue: "Songs you like, playlists you make and everything you import are kept here.")
    static let emptyButton = String(localized: "library.emptyButton", defaultValue: "Import music")

    static let profileLabel = String(localized: "profile.label", defaultValue: "Profile")
}
