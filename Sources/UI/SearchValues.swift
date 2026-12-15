import CoreGraphics
import SwiftUI

/// Every value of the Search tab, from Nikola's brief (15 Dec) and `design/Search.dc.html`
/// (marked "HTML"). Nothing is rounded; the mockup wins. Canvas 402 x 874 pt; x and y are
/// measured from the screen's top-left. Colours and glass come from `HomeValues` (not copied).
/// Strings live in `SearchStrings`.
enum SearchValues {
    enum Content {
        /// Scroll container: padding 70 top, 210 bottom (the last row clears the dock).
        static let paddingTop: CGFloat = 70
        static let paddingBottom: CGFloat = 210
    }

    /// The field scrolls with the list (HTML: it is inside the scroll container).
    enum Field {
        static let height: CGFloat = 32
        static let sideMargin: CGFloat = 16
        /// HTML: padding 0 14px inside the capsule. No search icon (Nikola, 15 Dec).
        static let innerPadding: CGFloat = 14
        /// HTML: gap 8 between the text and the clear button.
        static let gap: CGFloat = 8
        static let textSize: CGFloat = 17
        /// HTML: the field's colour rgba(244,246,247,0.6), used for the placeholder.
        static let placeholderOpacity: Double = 0.6
    }

    /// Grey clear-circle X, only while there is text.
    enum ClearButton {
        static let size: CGFloat = 16
        /// rgba(244,246,247,0.55)
        static let fillOpacity: Double = 0.55
        /// The X: 8 x 8, stroke #121416 (HomeValues.Colours.screenBase) 3.2 in a 24 viewBox.
        static let crossSize: CGFloat = 8
        /// Claude's proposal: 44 pt touch area around the 16 pt circle.
        static let hitSize: CGFloat = 44
    }

    enum Results {
        /// HTML: margin-top 16 under the field, gap 16 between rows.
        static let marginTop: CGFloat = 16
        static let gap: CGFloat = 16
    }

    /// HTML: 48 pt row + 16 gap = 64 pt pitch.
    enum Row {
        static let height: CGFloat = 48
        static let paddingLeft: CGFloat = 16
        static let coverSize: CGFloat = 48
        static let coverRadius: CGFloat = 4
        static let coverGap: CGFloat = 12
        /// Text column x = 16 + 48 + 12.
        static let textX: CGFloat = 76
        /// HTML: margin-right 76 -> 402 - 76 - 76.
        static let textWidth: CGFloat = 250

        static let titleSize: CGFloat = 16
        static let titleLineHeight: CGFloat = 17
        static let titleTop: CGFloat = 6.7

        static let subtitleSize: CGFloat = 14
        static let subtitleLineHeight: CGFloat = 16
        static let subtitleTop: CGFloat = 27.3
        /// 70% white (HomeValues.Colours.textSecondary).

        /// "•" between parts: 11 pt, margin 0 5, raised 1 pt (vertical-align 1px).
        static let separatorSize: CGFloat = 11
        static let separatorMargin: CGFloat = 5
        static let separatorRaise: CGFloat = 1
    }

    /// The "E" badge before "Song" when the song is explicit.
    enum ExplicitBadge {
        static let size: CGFloat = 13
        static let radius: CGFloat = 3
        /// rgba(244,246,247,0.65)
        static let fillOpacity: Double = 0.65
        /// Letter #121416 (HomeValues.Colours.screenBase), 9.5 pt bold.
        static let letterSize: CGFloat = 9.5
        static let letterWeight: Font.Weight = .bold // 700
        static let marginRight: CGFloat = 6
        static let raise: CGFloat = 1
    }

    /// Dots: inert (no song actions yet). HTML: right 58, top 22, 16.3 x 4 -> centre x 335.8.
    enum Dots {
        static let x: CGFloat = 402 - 58 - 16.3
        static let y: CGFloat = 22
        static let width: CGFloat = 16.3
        static let height: CGFloat = 4
        /// rgba(244,246,247,0.6)
        static let opacity: Double = 0.6
    }

    /// Like / liked circle. HTML: right 16.8, top 15.7, 16.5 x 16.5 -> centre x 377.
    enum LikeCircle {
        static let size: CGFloat = 16.5
        static let x: CGFloat = 402 - 16.8 - 16.5
        static let y: CGFloat = 15.7
        static let centreX: CGFloat = 377
        /// Plus: #f4f6f7 at 85% (stroke-opacity .85). Liked: blue circle + dark check (asset colours).
        static let plusOpacity: Double = 0.85
        /// Claude's proposal: 44 x 44 touch area centred on the circle (fits the 48 pt row).
        static let hitSize: CGFloat = 44
    }

    /// Error line under the field when a search fails (Claude's proposal; quiet, no design).
    enum Message {
        static let fontSize: CGFloat = 15
        static let marginTop: CGFloat = 16
        static let sidePadding: CGFloat = 16
    }

    enum Icon {
        static let more = "row-more"
        /// Same drawing as Now Playing's `add` (circle r10, stroke 2.4).
        static let add = "add"
        static let added = "row-added"
        static let clear = "clear-x"
    }
}
