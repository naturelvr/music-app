import Foundation

/// The song row "..." card (board SongMenu, 0.16.0). Pure; tested on Ubuntu.
enum SongMenuItem: CaseIterable, Sendable {
    case share, addToPlaylist, exclude, removeFromPlaylist, addToQueue, goToQueue, goToAlbum, goToArtist, goToRadio
    /// 0.20.0: album and YouTube playlist rows. The title says Add or Remove (liked or not).
    case addToLiked
    /// YouTube can't hide songs; ours would hide them in the app only. Inert for now.
    case hideInAlbum, hideInPlaylist

    /// Items that do something today; the others are visible but inert.
    var isBuilt: Bool {
        switch self {
        case .addToPlaylist, .removeFromPlaylist, .addToQueue, .goToQueue, .goToAlbum, .goToArtist, .addToLiked: true
        case .share, .exclude, .goToRadio, .hideInAlbum, .hideInPlaylist: false
        }
    }
}

enum SongMenuLogic {
    /// Board: card 385 x 481.6 at (8.5, 386) with seven items, item pitch 53.7; the card's bottom
    /// stays at 867.6 for any number of items. 0.18.0: Go to album and Go to artist after Go to
    /// Queue (nine items: 589 high from 278.6).
    static let cardTop: Double = 386
    static let cardHeight: Double = 481.6
    static let itemPitch: Double = 53.7

    /// The board's order, with Go to album / artist before Go to radio (0.18.0). "Remove from this
    /// playlist" only on rows of my own playlists.
    static func items(onMyPlaylist: Bool) -> [SongMenuItem] {
        items(for: onMyPlaylist ? .myPlaylist : .other)
    }

    /// 0.20.0: each page's own items (approved demo, from Nikola's Spotify screenshots).
    static func items(for place: SongMenuPlace) -> [SongMenuItem] {
        switch place {
        case .other:
            [.share, .addToPlaylist, .exclude, .addToQueue, .goToQueue, .goToAlbum, .goToArtist, .goToRadio]
        case .myPlaylist:
            [.share, .addToPlaylist, .exclude, .removeFromPlaylist, .addToQueue, .goToQueue, .goToAlbum, .goToArtist,
             .goToRadio]
        case .album:
            [.share, .addToPlaylist, .addToLiked, .addToQueue, .hideInAlbum, .goToArtist]
        case .ytPlaylist:
            [.share, .addToLiked, .addToPlaylist, .hideInPlaylist, .exclude, .addToQueue, .goToQueue]
        case .artistPopular:
            [.share, .addToPlaylist, .addToQueue, .goToAlbum, .goToRadio]
        }
    }

    /// Items on the board (its height is for this many).
    static let boardItemCount = 7

    /// Card height and top for `count` items (bottom fixed).
    static func height(itemCount count: Int) -> Double {
        cardHeight + Double(count - boardItemCount) * itemPitch
    }

    static func top(itemCount count: Int) -> Double {
        cardTop + (cardHeight - height(itemCount: count))
    }
}

/// The playlist picker (board PickPlaylist). Pure; tested on Ubuntu.
enum PickerLogic {
    /// A row is checked when every picked song is in it (one song: that song is there).
    static func isChecked(songIDs: [String], in playlistIDs: Set<String>) -> Bool {
        !songIDs.isEmpty && songIDs.allSatisfy(playlistIDs.contains)
    }

    /// Row order, fixed when the picker opens: playlists that already hold the song(s) first
    /// ("Saved in"), then Liked Songs, then the others; each group keeps the given order.
    /// `likedChecked` = the Liked Songs row is checked at open.
    enum Row: Equatable { case liked, playlist(Int) }
    static func order(checked: [Bool], likedChecked: Bool) -> [Row] {
        var saved: [Row] = []
        var rest: [Row] = []
        if likedChecked { saved.append(.liked) } else { rest.append(.liked) }
        for (i, c) in checked.enumerated() {
            if c { saved.append(.playlist(i)) } else { rest.append(.playlist(i)) }
        }
        return saved + rest
    }
}
