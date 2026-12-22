import Foundation

/// The song menu ("..." and touch and hold), 0.25.0: one list for every page. Pure; tested on Ubuntu.
enum SongMenuItem: Hashable, Sendable {
    /// The title says Add or Remove (liked or not).
    case like
    case addToPlaylist, addToQueue, share
    case goToAlbum, goToArtist
    case removeFromPlaylist
}

/// Where the song is shown: only what makes no sense there is left out.
enum SongMenuPlace: Hashable, Sendable {
    case other
    case myPlaylist
    /// Already on its album.
    case album
    /// Already on its artist.
    case artist
    /// It has its own like button, and the song is already playing.
    case nowPlaying
}

enum SongMenuLogic {
    /// The menu's groups (a line between them): save and add, go to, remove.
    static func groups(for place: SongMenuPlace) -> [[SongMenuItem]] {
        var keep: [SongMenuItem] = [.like, .addToPlaylist, .addToQueue, .share]
        var go: [SongMenuItem] = [.goToAlbum, .goToArtist]
        switch place {
        case .other, .myPlaylist: break
        case .album: go = [.goToArtist]
        case .artist: go = [.goToAlbum]
        case .nowPlaying: keep = [.addToPlaylist, .share]
        }
        return [keep, go] + (place == .myPlaylist ? [[.removeFromPlaylist]] : [])
    }
}
