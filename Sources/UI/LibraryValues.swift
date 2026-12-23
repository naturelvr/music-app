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
        /// The boxes of the options and new-playlist buttons.
        static let buttonSize: CGFloat = 40
        /// List / grid and the order: three shrinking lines (0.41.0), 44 pt touch target.
        static let optionsWidth: CGFloat = 20
        static let optionsHitSize: CGFloat = 44
        static let plusWidth: CGFloat = 18.2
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
        // 0.16.1: no hairlines between rows (Nikola, 20 Dec).
    }

    enum Grid {
        static let columns = 3
        static let gap: CGFloat = 16
        static let sidePadding: CGFloat = 16
        static let marginTop: CGFloat = 6
        /// (402 - 2 x 16 - 2 x 16) / 3.
        static let cellWidth: CGFloat = (402 - 2 * 16 - 2 * 16) / 3
        static let coverRadius: CGFloat = 10
        static let titleSize: CGFloat = 16
        static let titleTop: CGFloat = 8
        static let titleLineHeight: CGFloat = 18
        static let subtitleSize: CGFloat = 14
        static let subtitleTop: CGFloat = 3
        static let subtitleLineHeight: CGFloat = 16
    }

    enum Cover {
        /// Liked songs: linear-gradient(135deg, #4a1ff0, #6a7df5 62%, #a8e6cf).
        static let likedStops: [Gradient.Stop] = [
            .init(color: Color(.sRGB, red: 0x4A / 255, green: 0x1F / 255, blue: 0xF0 / 255), location: 0),
            .init(color: Color(.sRGB, red: 0x6A / 255, green: 0x7D / 255, blue: 0xF5 / 255), location: 0.62),
            .init(color: Color(.sRGB, red: 0xA8 / 255, green: 0xE6 / 255, blue: 0xCF / 255), location: 1),
        ]
        /// White filled star (0.35.0), 50% of the cover's side.
        static let starFraction: CGFloat = 0.5
        /// Other playlists: 2 x 2 collage of the first four song covers, no gaps.
        static let collageCount = 4
    }

    /// One quiet line under the header when the library is empty.
    enum Empty {
        static let fontSize: CGFloat = 15
        /// Claude's proposal: same spacing as the list's margin-top.
        static let marginTop: CGFloat = 14
        static let paddingLeft: CGFloat = 16
    }

    /// `@AppStorage` key for list / grid.
    static let layoutKey = "library.layout"
}
