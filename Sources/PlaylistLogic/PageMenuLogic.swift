import Foundation

/// Items of the menus of albums, playlists and artists (their page's "..." and touch and hold).
enum PageMenuItem: Hashable, Sendable {
    /// Only on the page itself.
    case sort
    case addToThisPlaylist, editPlaylist, nameAndDetails
    /// The title says Add or Remove.
    case saveToLibrary(saved: Bool)
    case follow(following: Bool)
    case addToPlaylist, addToOtherPlaylist, addToQueue, share
    case goToArtist
    case deletePlaylist
}

/// The menus' groups, with a line between them (0.25.0): Sort, save and add, go to, delete.
/// `onPage`: the page's own "..."; false: touch and hold on its row or tile.
enum PageMenuLogic {
    static func liked(onPage: Bool) -> [[PageMenuItem]] {
        sort(onPage) + [[.addToOtherPlaylist, .addToQueue]]
    }

    /// An empty playlist leaves out the items that need songs.
    static func myPlaylist(isEmpty: Bool, onPage: Bool) -> [[PageMenuItem]] {
        let edit: [[PageMenuItem]] = isEmpty
            ? [[.addToThisPlaylist, .nameAndDetails]]
            : [[.addToThisPlaylist, .editPlaylist, .nameAndDetails], [.addToOtherPlaylist, .addToQueue]]
        return sort(onPage) + edit + [[.deletePlaylist]]
    }

    static func ytPlaylist(saved: Bool, onPage: Bool) -> [[PageMenuItem]] {
        sort(onPage) + [[.saveToLibrary(saved: saved), .addToOtherPlaylist, .addToQueue, .share]]
    }

    /// `onArtistPage`: held on its artist's page, where Go to artist leads nowhere.
    static func album(saved: Bool, onArtistPage: Bool = false) -> [[PageMenuItem]] {
        [[.saveToLibrary(saved: saved), .addToPlaylist, .addToQueue, .share]] + (onArtistPage ? [] : [[.goToArtist]])
    }

    /// Touch and hold only: the artist page has a Follow and a Share button.
    static func artist(following: Bool) -> [[PageMenuItem]] {
        [[.follow(following: following), .share]]
    }

    /// A mix (0.45.0): no Share, it has no link. `isArtistMix`: also Go to artist.
    static func mix(isArtistMix: Bool) -> [[PageMenuItem]] {
        [[.addToOtherPlaylist, .addToQueue]] + (isArtistMix ? [[.goToArtist]] : [])
    }

    private static func sort(_ onPage: Bool) -> [[PageMenuItem]] { onPage ? [[.sort]] : [] }
}

/// Links to share (YouTube Music's own forms).
enum ShareLinks {
    static func song(_ videoID: String) -> String { "https://music.youtube.com/watch?v=" + videoID }

    /// Playlist ids from browse start with "VL".
    static func playlist(_ browseID: String) -> String {
        "https://music.youtube.com/playlist?list=" + (browseID.hasPrefix("VL") ? String(browseID.dropFirst(2)) : browseID)
    }

    static func album(_ browseID: String) -> String { "https://music.youtube.com/browse/" + browseID }
    static func artist(_ channelID: String) -> String { "https://music.youtube.com/channel/" + channelID }
}
