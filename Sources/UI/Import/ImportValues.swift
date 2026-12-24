import SwiftUI

/// Import music (0.49.0), from the approved boards `import-1-where` to `import-4-file`. Points on the
/// 402 x 874 screen; groups, rows, section titles and tiles are Settings' own.
enum ImportValues {
    /// Everything that isn't in a group: 20 from the sides.
    static let side: CGFloat = 20

    enum Colours {
        /// "Paste a link": the text at 40%.
        static let hint = SettingsValues.Colours.text.opacity(0.4)
        /// "Paste": white 14% on the group's 7% on black. iOS wants a solid colour.
        static let paste = UIColor(white: 0.2, alpha: 1)
        static let pasteText = UIColor(red: 0xF4 / 255, green: 0xF6 / 255, blue: 0xF7 / 255, alpha: 1)
        static let pillText = Color(red: 0x0B / 255, green: 0x0C / 255, blue: 0x0D / 255)
        static let track = Color.white.opacity(0.14)
        /// The box of a song that wasn't found.
        static let emptyCover = Color.white.opacity(0.08)
        static let emptyNote = SettingsValues.Colours.text.opacity(0.4)
        static let dimmedTitle = SettingsValues.Colours.text.opacity(0.75)
        /// Playlists whose turn comes later.
        static let laterTitle = SettingsValues.Colours.text.opacity(0.55)
        static let laterLine = SettingsValues.Colours.text.opacity(0.4)
        static let sheet = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)
        static let handle = Color.white.opacity(0.28)
        static let sheetLine = SettingsValues.Colours.text.opacity(0.6)
    }

    /// The button is at least this big; iOS decides how much its text needs.
    enum Paste {
        static let width: CGFloat = 80
        static let height: CGFloat = 32
        static let mostWidth: CGFloat = 130
        static let mostHeight: CGFloat = 44
        static let right: CGFloat = 14
        static let clear: CGFloat = 18
        static let clearRight: CGFloat = 18
    }

    /// The white button: 48 high, 16 from the sides.
    enum Pill {
        static let height: CGFloat = 48
        static let side: CGFloat = 16
        static let textSize: CGFloat = 17
        static let footGap: CGFloat = 8
    }

    /// One playlist: its cover, name and service.
    enum Header {
        static let cover: CGFloat = 72
        static let radius: CGFloat = 6
        static let gap: CGFloat = 16
        static let nameSize: CGFloat = 22
        static let nameTop: CGFloat = 11
        static let lineSize: CGFloat = 14
        static let lineGap: CGFloat = 3
        /// To the progress, and to the tiles.
        static let progressGap: CGFloat = 22
        static let tilesGap: CGFloat = 18
    }

    enum Progress {
        static let titleSize: CGFloat = 15
        static let rowHeight: CGFloat = 19
        static let barGap: CGFloat = 10
        static let bar: CGFloat = 6
        static let footGap: CGFloat = 14
        static let songsGap: CGFloat = 19
        /// A file's page has no header: 4 lower than other pages' content.
        static let top: CGFloat = 4
    }

    enum List {
        static let pillGap: CGFloat = 16
        static let boxGap: CGFloat = 18
        static let toCheckShown = 3
        static let missingShown = 2
        static let foundShown = 3
        static let noteWidth: CGFloat = 15
        static let chevronInset: CGFloat = 12
        static let tickWidth: CGFloat = 15
    }

    enum Guide {
        static let number: CGFloat = 24
        static let numberTop: CGFloat = 11
        static let numberSize: CGFloat = 13
        static let gap: CGFloat = 14
        static let textSize: CGFloat = 15
        static let lineSpacing: CGFloat = 2
        static let textPadding: CGFloat = 13
        static let divider: CGFloat = 54
        static let buttonGap: CGFloat = 16
        static let noteGap: CGFloat = 12
        static let paragraphGap: CGFloat = 15
    }

    /// "Which one is it?": 474 high with three versions.
    enum Sheet {
        static let base: CGFloat = 282
        static let radius: CGFloat = 40
        static let scrim: Double = 0.5
        static let row: CGFloat = 64
        static let cover: CGFloat = 48
        static let titleTop: CGFloat = 27
        static let lineTop: CGFloat = 52
        static let rowsTop: CGFloat = 88
        static let textX: CGFloat = 82
        static let textRight: CGFloat = 30
        static let hintGap: CGFloat = 10
        static let button: CGFloat = 48
        static let buttonGap: CGFloat = 45

        static func height(versions: Int) -> CGFloat { base + row * CGFloat(versions) }
    }
}
