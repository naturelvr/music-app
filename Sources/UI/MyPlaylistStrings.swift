import Foundation

/// UI strings of my playlists' pages and the Create sheet (0.15.0), English as on the boards.
enum MyPlaylistStrings {
    /// The owner label under the title and in Library ("nikola" on the boards). The app has no
    /// user name yet; one constant so a name from Settings can replace it later. Not translated.
    static let ownerName = "nikola"

    static let createTitle = String(localized: "create.title", defaultValue: "Give your playlist a name")
    static let create = String(localized: "create.button", defaultValue: "Create")
    static let close = String(localized: "create.close", defaultValue: "Close")

    static let addToThisPlaylist = String(localized: "myPlaylist.addToThis", defaultValue: "Add to this playlist")
    static let recommended = String(localized: "myPlaylist.recommended", defaultValue: "Recommended songs")
    static let refresh = String(localized: "myPlaylist.refresh", defaultValue: "Refresh")
    static let addSong = String(localized: "myPlaylist.addSong", defaultValue: "Add to playlist")
    static let findInPlaylist = String(localized: "myPlaylist.find", defaultValue: "Find in playlist")

    static func minutes(_ m: Int) -> String {
        String(localized: "myPlaylist.minutes", defaultValue: "\(m) min")
    }
    static func hoursMinutes(_ h: Int, _ m: Int) -> String {
        String(localized: "myPlaylist.hoursMinutes", defaultValue: "\(h)h \(m)m")
    }
    /// "0 min", "45 min", "2h 32m".
    static func duration(seconds: Int) -> String {
        let p = DurationText.parts(seconds: seconds)
        return p.hours == 0 ? minutes(p.minutes) : hoursMinutes(p.hours, p.minutes)
    }

    // "..." menu.
    static let chipSort = String(localized: "myPlaylist.chip.sort", defaultValue: "Sort")
    static let chipDetails = String(localized: "myPlaylist.chip.details", defaultValue: "Name & details")
    static let menuDelete = String(localized: "menu.delete", defaultValue: "Delete playlist")

    // Add sheet (0.16.0; boards AddToPlaylist, AddFind, AddFindResults).
    static let addSheetTitle = String(localized: "addSheet.title", defaultValue: "Add to Playlist")
    static let addSheetFind = String(localized: "addSheet.find", defaultValue: "Find")
    static let addSheetSongs = String(localized: "addSheet.tab.songs", defaultValue: "Songs")
    static let addSheetLiked = String(localized: "addSheet.tab.liked", defaultValue: "From your Liked Songs")
    static let addSheetRecent = String(localized: "addSheet.tab.recent", defaultValue: "Recently played")
    static let addSheetField = String(localized: "addSheet.field", defaultValue: "What would you like to add?")
    static let addSheetBack = String(localized: "addSheet.back", defaultValue: "Back")
    static let addSheetClear = String(localized: "addSheet.clear", defaultValue: "Clear")
    static let addSheetAdded = String(localized: "addSheet.added", defaultValue: "Added")

    // Song menu (0.16.0, SongMenu board). Share, Add to playlist and Add to Queue reuse
    // menu.share, myPlaylist.addSong and menu.addToQueue.
    static let songMenuRemove = String(localized: "songMenu.remove", defaultValue: "Remove from this playlist")

    // Playlist picker (PickPlaylist board).
    static let pickerDone = String(localized: "picker.done", defaultValue: "Done")
    static let pickerSavedIn = String(localized: "picker.savedIn", defaultValue: "Saved in")
    static let pickerNewPlaylist = String(localized: "picker.newPlaylist", defaultValue: "New playlist")

    // Now Playing "..." (NowPlayingMenu board): two lines each.
    static let nowPlayingAddToPlaylist = String(localized: "nowPlaying.menu.addToPlaylist", defaultValue: "Add to\nplaylist")
    static let nowPlayingAddToQueue = String(localized: "nowPlaying.menu.addToQueue", defaultValue: "Add to\nQueue")
}
