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
    }

    private(set) var sheet: Sheet?
    /// Bumped to close the open sheet with its animation (X, Done, Cancel).
    private(set) var closeRequest = 0
    /// Bumped by a song menu's "Go to Queue": Now Playing opens and shows its Queue sheet.
    private(set) var queueRequest = 0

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

    func closed() {
        sheet = nil
    }

    func requestQueue() {
        queueRequest += 1
    }
}
