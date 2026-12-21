import SwiftUI

/// Pages pushed inside a tab (`PageNavigation`). Library's own pages and, from 0.18.0, artist and
/// album pages in any tab.
enum AppRoute: Hashable {
    case liked
    /// One of my playlists (0.15.0).
    case playlist(UUID)
    /// 0.18.0: an artist page.
    case artist(ArtistRef)
    /// 0.18.0: an album, single or EP.
    case album(AlbumRef)
    /// 0.19.0: a YouTube Music playlist (Search, the artist page's playlist tiles, Library).
    case ytPlaylist(YTPlaylistRef)
    /// "See discography" / "Show all": the artist's releases with the chips.
    case releases(artistID: String)
    /// The About card's page.
    case artistAbout(artistID: String)
    /// "You liked": my liked songs by this artist.
    case artistLiked(artistID: String, name: String)
    /// 0.23.0: Settings (the "N" on Your Library) and its pages.
    case settings
    case settingsListening
    case settingsRecent
    case settingsPlayback
    case settingsAppearance
    case settingsStorage
}

/// An artist page to open. `id` nil: found from `song` first (a song without its artist's id).
struct ArtistRef: Hashable {
    var id: String?
    var name: String
    var song: Song? = nil
}

/// An album page to open. `id` nil: found from `song` first.
struct AlbumRef: Hashable {
    var id: String?
    var title: String
    var song: Song? = nil
}

/// A YouTube Music playlist page to open (browse id VL...).
struct YTPlaylistRef: Hashable {
    var id: String
    var title: String
}

/// What the artist and album pages work with (one value instead of eight parameters).
struct PageServices {
    let player: Player
    let metrics: Metrics
    let likes: LikedSongs
    let playlists: Playlists
    let sheets: PlaylistSheets
    let browse: BrowseStore
    let collections: SavedCollections
    /// Pushes a page on the current tab.
    let open: (AppRoute) -> Void
    /// Back button.
    let back: () -> Void
    /// The dock is compact (scrolled down): the bottom fade is short.
    let dockCollapsed: Bool
    /// Scroll offset changes (old, new), for the dock's collapse rule.
    let onScroll: (CGFloat, CGFloat) -> Void
}
