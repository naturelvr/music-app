import Foundation
import Observation

/// Which playlist sheet is open (0.16.0): the Add sheet (one of my playlists) or the playlist
/// picker (one or more songs). One place, so the page "...", the song menus and Now Playing all
/// open the same sheets. RootView shows them above the dock; Now Playing shows the picker above
/// itself while it is open.
@MainActor
@Observable
final class PlaylistSheets {
    enum Sheet: Equatable {
        case add(playlistID: UUID)
        /// `source` names where it came from, for the debug log.
        case pick(songs: [Song], source: String)
        /// The song row "..." card. `playlistID`: the row is on that playlist of mine (the card
        /// then offers "Remove from this playlist"). `context`: the queue's name for Add to Queue.
        case songMenu(song: Song, playlistID: UUID?, context: String, place: SongMenuPlace)
        /// 0.20.0: album / artist "..." sheet; the page that opened it handles the choice
        /// (`pageMenuHandler`).
        case pageMenu(PageMenuHeader, items: [PageMenuItem])
        /// Sort sheet for a playlist (`key`: the UserDefaults key of its order).
        case sort(key: String, options: [PlaylistSort])
        /// Name & details of one of my playlists.
        case details(playlistID: UUID)
        /// Edit playlist (full screen).
        case edit(playlistID: UUID)
        /// The picker's "New playlist": the Create sheet, then the songs go into the new playlist.
        case create(songs: [Song], source: String)
    }

    /// Header of the album / artist sheet.
    struct PageMenuHeader: Equatable {
        var artworkURL: String?
        var round: Bool
        var title: String
        var subtitle: String?
    }

    /// The page's answer to a choice in its sheet (set with `.pageMenu`).
    @ObservationIgnored private(set) var pageMenuHandler: ((PageMenuItem) -> Void)?

    func openPageMenu(_ header: PageMenuHeader, items: [PageMenuItem], handler: @escaping (PageMenuItem) -> Void) {
        pageMenuHandler = handler
        sheet = .pageMenu(header, items: items)
    }

    func openSort(key: String, options: [PlaylistSort]) {
        sheet = .sort(key: key, options: options)
    }

    func openDetails(_ playlistID: UUID) {
        sheet = .details(playlistID: playlistID)
    }

    func openEdit(_ playlistID: UUID) {
        sheet = .edit(playlistID: playlistID)
    }

    /// Delete playlist asks first (native alert, shown by RootView).
    var deleteRequest: UUID?

    func requestDelete(_ playlistID: UUID) {
        deleteRequest = playlistID
    }

    private(set) var sheet: Sheet?
    /// Bumped to close the open sheet with its animation (X, Done, Cancel).
    private(set) var closeRequest = 0
    /// Bumped by a song menu's "Go to Queue": RootView opens Now Playing, which shows its Queue.
    private(set) var queueRequest = 0
    /// Set with `queueRequest`; Now Playing clears it when it opens the Queue.
    var openQueueOnPlayer = false
    /// Opened once the current sheet has animated out (song menu -> picker).
    private var next: Sheet?

    func openAdd(_ playlistID: UUID) {
        sheet = .add(playlistID: playlistID)
    }

    func openPicker(_ songs: [Song], source: String) {
        guard !songs.isEmpty else { return }
        sheet = .pick(songs: songs, source: source)
    }

    /// Animated close (the sheet calls `closed()` once it is off the screen).
    func requestClose() {
        closeRequest += 1
    }

    func openSongMenu(_ song: Song, playlistID: UUID?, context: String, place: SongMenuPlace? = nil) {
        sheet = .songMenu(song: song, playlistID: playlistID, context: context,
                          place: place ?? (playlistID == nil ? .other : .myPlaylist))
    }

    /// Closes the open sheet with its animation, then opens `sheet`.
    func replace(with sheet: Sheet) {
        next = sheet
        requestClose()
    }

    func closed() {
        sheet = next
        next = nil
    }

    /// Drops the sheet without its animation (its view is going away, e.g. Now Playing opens or
    /// closes over it), so it never comes back by itself.
    func dismissNow() {
        sheet = nil
        next = nil
    }

    func requestQueue() {
        openQueueOnPlayer = true
        queueRequest += 1
    }

    /// 0.18.0: a page to open on the current tab (Now Playing's artist name and menu, a song
    /// menu's Go to artist / album). RootView closes Now Playing if it is open and pushes it.
    private(set) var pageRequest: AppRoute?
    private(set) var pageRequestCount = 0

    func requestPage(_ route: AppRoute) {
        pageRequest = route
        pageRequestCount += 1
    }
}
