import CoreGraphics
import SwiftUI

/// Every value of the Library tab, from Nikola's brief (15 Dec) and `design/Library.dc.html`
/// (list) / `design/LibraryGrid.dc.html` (grid), marked "HTML" where only the code says it.
/// Nothing is rounded; the mockup wins. Canvas 402 x 874 pt. Colours and glass come from
/// `HomeValues` (not copied). Strings live in `LibraryStrings`.
enum LibraryValues {
    enum Content {
        static let paddingTop: CGFloat = 64
        static let paddingBottom: CGFloat = 210
    }

    enum Header {
        static let height: CGFloat = 44
        static let marginTop: CGFloat = 2
        static let paddingLeft: CGFloat = 16
        static let paddingRight: CGFloat = 12.5
        static let titleSize: CGFloat = 30
        static let titleWeight: Font.Weight = .bold // 700
        static let titleTracking: CGFloat = -0.3
        static let titleMarginLeft: CGFloat = 12
        /// Search-in-library and new-playlist buttons (both inert for now).
        static let buttonSize: CGFloat = 40
        static let iconSize: CGFloat = 22
        static let plusMarginLeft: CGFloat = 8
    }

    /// The shared "N" profile button (glass circle). Lives only on Library.
    enum Profile {
        static let size: CGFloat = 40
        static let letterSize: CGFloat = 16
        static let letterWeight: Font.Weight = .semibold // 600
    }

    /// Hidden for now (no albums/artists, and one kind of playlist). Values kept for later.
    enum Pills {
        static let marginTop: CGFloat = 10
        static let sidePadding: CGFloat = 16
        static let gap: CGFloat = 8
        static let height: CGFloat = 27
        static let horizontalPadding: CGFloat = 12
        static let textSize: CGFloat = 13.5
    }

    enum SortRow {
        /// With the pills hidden this is measured from the header's bottom.
        static let marginTop: CGFloat = 16
        static let height: CGFloat = 24
        static let paddingLeft: CGFloat = 18
        static let paddingRight: CGFloat = 20
        static let sortIconWidth: CGFloat = 13
        static let sortIconHeight: CGFloat = 14
        static let iconTextGap: CGFloat = 10
        static let textSize: CGFloat = 13
        static let toggleIconSize: CGFloat = 12
        /// HTML: padding 4 around the toggle icon (12 + 2 x 4 = 20 pt visual box).
        static let togglePadding: CGFloat = 4
        /// Real touch target (Nikola: at least 44).
        static let toggleHitSize: CGFloat = 44
    }

    enum List {
        static let marginTop: CGFloat = 14
        static let rowHeight: CGFloat = 64
        static let rowGap: CGFloat = 16
        static let paddingLeft: CGFloat = 16
        static let coverSize: CGFloat = 64
        static let coverRadius: CGFloat = 6
        static let coverGap: CGFloat = 12
        static let titleSize: CGFloat = 17
        static let titleTop: CGFloat = 14
        static let titleLineHeight: CGFloat = 18
        static let subtitleSize: CGFloat = 14
        static let subtitleTop: CGFloat = 35
        static let subtitleLineHeight: CGFloat = 16
        /// Hairline: x 92 to the right edge, 8 pt below the row.
        static let separatorX: CGFloat = 92
        static let separatorBelow: CGFloat = 8
        static let separatorHeight: CGFloat = 1
        /// rgba(255,255,255,0.10)
        static let separatorColour = Color.white.opacity(0.10)
    }

    enum Grid {
        static let columns = 3
        static let gap: CGFloat = 16
        static let sidePadding: CGFloat = 16
        static let marginTop: CGFloat = 6
        /// (402 - 2 x 16 - 2 x 16) / 3.
        static let cellWidth: CGFloat = (402 - 2 * 16 - 2 * 16) / 3
        static let coverRadius: CGFloat = 8
        static let titleSize: CGFloat = 16
        static let titleTop: CGFloat = 8
        static let titleLineHeight: CGFloat = 18
        static let subtitleSize: CGFloat = 14
        static let subtitleTop: CGFloat = 3
        static let subtitleLineHeight: CGFloat = 16
    }

    /// Blue (HomeValues.Colours.tabSelected) pin, 14 pt, rotated 45 degrees, 4 pt before the subtitle.
    enum Pin {
        static let size: CGFloat = 14
        static let rotation: Double = 45
        static let gap: CGFloat = 4
    }

    enum Cover {
        /// Liked songs: linear-gradient(135deg, #4a1ff0, #6a7df5 62%, #a8e6cf).
        static let likedStops: [Gradient.Stop] = [
            .init(color: Color(.sRGB, red: 0x4A / 255, green: 0x1F / 255, blue: 0xF0 / 255), location: 0),
            .init(color: Color(.sRGB, red: 0x6A / 255, green: 0x7D / 255, blue: 0xF5 / 255), location: 0.62),
            .init(color: Color(.sRGB, red: 0xA8 / 255, green: 0xE6 / 255, blue: 0xCF / 255), location: 1),
        ]
        /// White filled heart, 50% of the cover's side.
        static let heartFraction: CGFloat = 0.5
        /// Other playlists: 2 x 2 collage of the first four song covers, no gaps.
        static let collageCount = 4
    }

    /// One quiet line under the sort row when the library is empty.
    enum Empty {
        static let fontSize: CGFloat = 15
        /// Claude's proposal: same spacing as the list's margin-top.
        static let marginTop: CGFloat = 14
        static let paddingLeft: CGFloat = 16
    }

    enum Icon {
        /// Same drawing as the dock's search icon (24 viewBox, stroke 2).
        static let search = "search"
        static let plus = "plus"
        static let sort = "sort"
        static let grid = "view-grid"
        static let list = "view-list"
        static let pin = "pin"
        static let heart = "heart"
    }

    /// `@AppStorage` key for list / grid.
    static let layoutKey = "library.layout"
}
