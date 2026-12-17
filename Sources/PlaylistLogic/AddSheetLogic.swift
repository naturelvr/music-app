import Foundation

/// The Add sheet's tabs (board AddToPlaylist, 0.16.0). Pure; tested on Ubuntu.
enum AddSheetTab: Int, CaseIterable, Sendable {
    /// Recommended songs for this playlist (the 5A engine's shown rows).
    case songs
    /// My liked songs, newest liked first.
    case liked
    /// My recent plays, newest first (the same history the recommendation seeds use).
    case recent
    /// Built, no content yet (Nikola: inert for now).
    case albums

    var hasContent: Bool { self != .albums }
}

/// The Find chips (boards AddFind / AddFindResults). Only Songs searches now; the others are
/// built so they can work once those features exist.
enum FindFilter: Int, CaseIterable, Sendable {
    case songs, playlists, albums, artists, podcasts

    var isAvailable: Bool { self == .songs }
}

enum AddSheetLayout {
    /// Gap between the field's bottom and the keyboard's top (AddFind: 511 - 448 - 48).
    static let fieldAboveKeyboard: Double = 15
    static let fieldHeight: Double = 48
    /// Field top at rest (AddToPlaylist) and in Find with the keyboard closed (AddFindResults).
    static let restTop: Double = 729
    static let findTop: Double = 714

    /// The field's top inside the sheet: a pure function of the keyboard height (the list never
    /// moves; only the field sits on the keyboard, as in the AddFind board).
    static func fieldTop(findMode: Bool, keyboardHeight: Double,
                         screenHeight: Double = 874, sheetTop: Double = 62) -> Double {
        guard keyboardHeight > 0 else { return findMode ? findTop : restTop }
        let keyboardTopInSheet = screenHeight - keyboardHeight - sheetTop
        return min(findMode ? findTop : restTop, keyboardTopInSheet - fieldAboveKeyboard - fieldHeight)
    }
}
