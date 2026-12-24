import Foundation

/// The playlist picker (board PickPlaylist). Pure; tested on Ubuntu.
enum PickerLogic {
    /// A row is checked when every picked song is in it (one song: that song is there).
    static func isChecked(songIDs: [String], in playlistIDs: some Sequence<String>) -> Bool {
        guard songIDs.count != 1 else { return playlistIDs.contains(songIDs[0]) }
        var missing = Set(songIDs)
        guard !missing.isEmpty else { return false }
        for id in playlistIDs where missing.remove(id) != nil && missing.isEmpty { return true }
        return false
    }

    /// Untick (0.26.0): the songs that leave the playlist. `addedNow` = what a tap on this row put in
    /// since the picker opened (nil: it was ticked already, so all picked songs leave). Songs that
    /// were there before an album was added stay.
    static func removedByUntick(songIDs: [String], addedNow: [String]?) -> [String] {
        guard let addedNow else { return songIDs }
        let added = Set(addedNow)
        return songIDs.filter(added.contains)
    }

    /// Row order, fixed when the picker opens: playlists that already hold the song(s) first
    /// ("Saved in"), then Liked Songs, then the others; each group keeps the given order.
    /// `likedChecked` = the Liked Songs row is checked at open. `showsLiked` = false leaves that row
    /// out (0.24.0: several songs at once, where a tap on it did nothing).
    enum Row: Equatable { case liked, playlist(Int) }
    static func order(checked: [Bool], likedChecked: Bool, showsLiked: Bool = true) -> [Row] {
        var saved: [Row] = []
        var rest: [Row] = []
        if showsLiked {
            if likedChecked { saved.append(.liked) } else { rest.append(.liked) }
        }
        for (i, c) in checked.enumerated() {
            if c { saved.append(.playlist(i)) } else { rest.append(.playlist(i)) }
        }
        return saved + rest
    }
}
