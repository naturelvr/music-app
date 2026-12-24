import SwiftUI

/// Your listening and its pages (0.51.0), from the boards `51-1-listening` and `51-2-pages`. What isn't here is
/// `SettingsValues`. Points on the 402 x 874 screen.
enum StatsValues {
    /// iOS's own switch, 324 wide, and the calendar button beside it.
    enum Period {
        static let height: CGFloat = 36
        static let side: CGFloat = 16
        static let gap: CGFloat = 10
        static let gapBelow: CGFloat = 16
        static let iconWidth: CGFloat = 18
        static let fill = Color.white.opacity(0.12)
        static let chosenFill = Color.white.opacity(0.24)
    }

    /// Bars in a group: the highest in the accent colour, its text over the right end.
    enum Chart {
        static let width: CGFloat = 338
        static let padding: CGFloat = 16
        /// Between the highest bar and the text.
        static let textHeight: CGFloat = 18
        static let below: CGFloat = 38
        static let labelTop: CGFloat = 7
        static let labelWidth: CGFloat = 60
        static let textSize: CGFloat = 11
        static let radius: CGFloat = 3
        static let lowest: CGFloat = 2
        static let wideGap: CGFloat = 6
        static let narrowGap: CGFloat = 2
        static let mostWide = 14
        static let bar = Color.white.opacity(0.26)
        static let line = Color.white.opacity(0.18)
        static let caption = SettingsValues.Colours.text.opacity(0.45)
        static let label = SettingsValues.Colours.text.opacity(0.5)
        /// The bars' height with the text over them.
        static let listening: CGFloat = 86
        static let hours: CGFloat = 60
        static let weekdays: CGFloat = 58
        static let song: CGFloat = 86
        static let artist: CGFloat = 46
        static let year: CGFloat = 48
    }

    enum Row {
        static let numberWidth: CGFloat = 32
        static let side: CGFloat = 16
        static let shown = 5
        static let gap: CGFloat = 12
    }

    enum ArtistTile {
        static let size: CGFloat = 82
        static let gap: CGFloat = 14
    }

    enum AlbumTile {
        static let size: CGFloat = 106
        static let gap: CGFloat = 12
        static let radius: CGFloat = 6
    }

    enum Tile {
        static let side: CGFloat = 20
        static let nameSize: CGFloat = 13
        static let nameGap: CGFloat = 8
        static let playsSize: CGFloat = 12
        static let playsGap: CGFloat = 2
        static let shown = 10
    }

    /// The accent-coloured card.
    enum Card {
        static let radius: CGFloat = 24
        static let side: CGFloat = 16
        static let padding: CGFloat = 18
        static let labelSize: CGFloat = 13
        static let nameSize: CGFloat = 26
        static let lineSize: CGFloat = 14
        static let gapAbove: CGFloat = 22
        /// "18,204 minutes" on a year's page.
        static let minutesSize: CGFloat = 34
    }

    /// A song's, album's or artist's page.
    enum Header {
        static let cover: CGFloat = 72
        static let radius: CGFloat = 6
        static let side: CGFloat = 20
        static let gap: CGFloat = 16
        static let nameSize: CGFloat = 22
        static let lineSize: CGFloat = 14
        static let lineGap: CGFloat = 4
        static let gapBelow: CGFloat = 18
    }

    static let gap: CGFloat = 16

    /// "TOP ARTIST" and "TOP SONG" on a year's page.
    enum Box {
        static let height: CGFloat = 164
        static let gap: CGFloat = 10
        static let labelSize: CGFloat = 12
        static let cover: CGFloat = 80
        static let nameSize: CGFloat = 15
        static let playsSize: CGFloat = 13
    }

    enum Sheet {
        static let height: CGFloat = 330
        static let titleTop: CGFloat = 27
        static let rowsTop: CGFloat = 72
        static let buttonTop: CGFloat = 210
    }

    /// The picture that is shared.
    enum Picture {
        static let width: CGFloat = 402
        static let height: CGFloat = 715
        static let scale: CGFloat = 3
        static let side: CGFloat = 28
        static let cover: CGFloat = 110
        static let coverGap: CGFloat = 8
        static let coverRadius: CGFloat = 8
        static let column: CGFloat = 168
        static let middle = Color(red: 0x1B / 255, green: 0x23 / 255, blue: 0x40 / 255)
        static let end = Color(red: 0x0B / 255, green: 0x0C / 255, blue: 0x10 / 255)
    }
}
