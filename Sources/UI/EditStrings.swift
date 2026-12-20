import Foundation

/// UI strings of playlist editing, Sort, Name & details and the page menus (0.20.0), English as in
/// the approved demo; Macedonian in `Resources/Localizable.xcstrings`.
enum EditStrings {
    static let editPlaylist = String(localized: "edit.title", defaultValue: "Edit playlist")
    static let selectItems = String(localized: "edit.selectItems", defaultValue: "Select items")
    static func selected(_ count: Int) -> String {
        String(localized: "edit.selected", defaultValue: "\(count) selected")
    }
    static let cancel = String(localized: "picker.cancel", defaultValue: "Cancel")
    static let save = String(localized: "edit.save", defaultValue: "Save")
    static let select = String(localized: "edit.select", defaultValue: "Select")
    static let move = String(localized: "edit.move", defaultValue: "Move")
    static let remove = String(localized: "queue.remove", defaultValue: "Remove")
    static let toTop = String(localized: "edit.toTop", defaultValue: "To top")
    static let toBottom = String(localized: "edit.toBottom", defaultValue: "To bottom")

    static let sortBy = String(localized: "sort.title", defaultValue: "Sort by")
    static func sortName(_ sort: PlaylistSort) -> String {
        switch sort {
        case .custom: String(localized: "sort.custom", defaultValue: "Custom order")
        case .title: String(localized: "sort.byTitle", defaultValue: "Title")
        case .artist: String(localized: "sort.byArtist", defaultValue: "Artist")
        case .album: String(localized: "sort.byAlbum", defaultValue: "Album")
        case .recentlyAdded: String(localized: "sort.recent", defaultValue: "Recently added")
        }
    }

    static let addDescription = String(localized: "details.addDescription", defaultValue: "Add description")
    static let playlistName = String(localized: "details.name", defaultValue: "Playlist name")
    static let changeCover = String(localized: "details.changeCover", defaultValue: "Change cover")
    static let makePublic = String(localized: "details.public", defaultValue: "Make public")

    static let deleteTitle = String(localized: "delete.title", defaultValue: "Delete playlist?")
    static func deleteMessage(_ name: String) -> String {
        String(localized: "delete.message", defaultValue: "“\(name)” will be deleted from your Library. This can’t be undone.")
    }
    static let delete = String(localized: "delete.button", defaultValue: "Delete")

    static let addToLiked = String(localized: "songMenu.addToLiked", defaultValue: "Add to Liked Songs")
    static let removeFromLiked = String(localized: "songMenu.removeFromLiked", defaultValue: "Remove from Liked Songs")
    static let hideInAlbum = String(localized: "songMenu.hideInAlbum", defaultValue: "Hide in this album")
    static let hideInPlaylist = String(localized: "songMenu.hideInPlaylist", defaultValue: "Hide in this playlist")
    static let switchToVideo = String(localized: "menu.video", defaultValue: "Switch to video")
    static let addToLibrary = String(localized: "menu.addToLibrary", defaultValue: "Add to Your Library")
    static let removeFromLibrary = String(localized: "menu.removeFromLibrary", defaultValue: "Remove from Your Library")
    static let follow = String(localized: "artist.follow", defaultValue: "Follow")
    static let unfollow = String(localized: "menu.unfollow", defaultValue: "Unfollow")
    static func addedToQueue(_ count: Int) -> String {
        String(localized: "menu.addedToQueue", defaultValue: "\(count) songs added to the queue")
    }
}
