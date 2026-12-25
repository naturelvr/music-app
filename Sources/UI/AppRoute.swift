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
    /// 0.45.0: a mix on Home, as it was when it was opened.
    case mix(Mix)
    /// "See discography" / "Show all": the artist's releases with the chips.
    case releases(artistID: String)
    /// The About card's page.
    case artistAbout(artistID: String)
    /// "You liked": my liked songs by this artist.
    case artistLiked(artistID: String, name: String)
    /// 0.23.0: Settings (the "N" on Your Library) and its pages.
    case settings
    case settingsListening
    /// 0.51.0: "Show all" in the statistics, one song, artist or album (by the book's key), and a year.
    case statsList(StatsList, StatsPeriod)
    case statsSong(String)
    case statsArtist(String)
    case statsAlbum(String)
    case statsYear(Int)
    /// 0.38.0: Autoplay and Crossfade.
    case settingsPlayback
    case settingsAppearance
    case settingsStorage
    /// 0.49.0: Import music, how to get a service's file, what is in it, one import, and "Show all" in it.
    case importMusic
    case importGuide(ImportService)
    case importFile
    case importFilePlaylists
    case importJob(UUID)
    case importSongs(UUID, ImportPart)
    /// 0.53.0: the first start's pages after the welcome; the artists also from an empty Home.
    case firstName
    case firstMusic
    case pickArtists
    /// 0.54.0: signing in, over the Welcome page.
    case createAccount
    case signIn
    case newPassword
    /// Also after a new email.
    case code
    /// Settings > the name.
    case account
    case changePassword
    /// Then Google is disconnected (0.55.0).
    case passwordForGoogle
    case newEmail

    /// Opens over the first start; any other page ends it.
    var isInFirstStart: Bool {
        switch self {
        case .firstName, .firstMusic, .pickArtists, .importMusic, .importGuide, .importFile, .importFilePlaylists,
             .importJob, .importSongs: true
        default: false
        }
    }
}

/// A section of an import's list.
enum ImportPart: Hashable {
    case toCheck, missing, found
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
    /// Without an id: the album is looked for by its name and this artist, not through a song (statistics).
    var artist: String? = nil
}

/// A YouTube Music playlist page to open (browse id VL...).
struct YTPlaylistRef: Hashable {
    var id: String
    var title: String
}

/// What the pages and their menus work with (one value instead of nine parameters).
struct PageServices {
    let player: Player
    let metrics: Metrics
    let likes: LikedSongs
    let playlists: Playlists
    let sheets: PlaylistSheets
    /// The app's toast (0.25.0).
    let toaster: Toaster
    let browse: BrowseStore
    let collections: SavedCollections
    let mixes: Mixes
    let imports: ImportModel
    /// Your listening's numbers (0.51.0).
    let stats: Stats
    /// Pushes a page on the current tab.
    let open: (AppRoute) -> Void
    /// Back button.
    let back: () -> Void
}
