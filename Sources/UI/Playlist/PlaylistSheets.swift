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
        /// Name & details of one of my playlists.
        case details(playlistID: UUID)
        /// Edit playlist (full screen).
        case edit(playlistID: UUID)
        /// The picker's "New playlist": the Create sheet, then the songs go into the new playlist.
        case create(songs: [Song], source: String)
        /// Import's "Which one is it?" (0.49.0).
        case importPick(jobID: UUID, place: Int)
        /// Your listening's own dates (0.51.0).
        case ownDates
        /// The own name and photo (0.53.0).
        case profile
    }

    func openProfile() {
        sheet = .profile
    }

    func openOwnDates() {
        sheet = .ownDates
    }

    func openImportPick(_ jobID: UUID, place: Int) {
        sheet = .importPick(jobID: jobID, place: place)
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
    /// Opened once the current sheet has animated out (picker -> New playlist).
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

    /// 0.18.0: a page to open on the current tab (Now Playing's artist name and menu). RootView closes Now Playing if it is open and pushes it.
    private(set) var pageRequest: AppRoute?
    private(set) var pageRequestCount = 0

    func requestPage(_ route: AppRoute) {
        pageRequest = route
        pageRequestCount += 1
    }
}
