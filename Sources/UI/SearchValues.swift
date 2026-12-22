import CoreGraphics
import SwiftUI

/// Every value of the Search tab, from Nikola's briefs (15 Dec), `design/Search.dc.html` and
/// `design/Search2.dc.html` + `design/Search-opening.png` (recent searches) (marked "HTML"). Nothing is rounded; the mockup wins. Canvas 402 x 874 pt; x and y are
/// measured from the screen's top-left. Colours and glass come from `HomeValues` (not copied).
/// Strings live in `SearchStrings`.
enum SearchValues {
    enum Content {
        /// Scroll container under the pinned field: padding 118 top (70 + 32 + 16), 210 bottom
        /// (the last row clears the dock).
        static let paddingTop: CGFloat = 118
        static let paddingBottom: CGFloat = 210
    }

    /// Pinned at the top; the list scrolls underneath it (Nikola, after b27).
    enum Field {
        /// Top edge, from the screen top.
        static let y: CGFloat = 70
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
        /// HTML: margin-top 16 under the content padding (first row at y 134), gap 16 between rows.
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
        /// Songs: 16 clear before the dots (x 327.7) (0.34.1, Nikola).
        static let songTextWidth: CGFloat = 235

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

    /// 0.19.0: artist rows' Follow pill (demo `.follow`): right 16, 34 high (top 7 in the 48 row),
    /// 16 inside, radius 17, 15 pt semibold, border 1.5 at 75%; following: border 35%, text 85%.
    /// The text column ends 110 from the right.
    enum FollowPill {
        static let right: CGFloat = 16
        static let height: CGFloat = 34
        static let paddingX: CGFloat = 16
        static let textSize: CGFloat = 15
        static let borderWidth: CGFloat = 1.5
        static let borderOpacity: Double = 0.75
        static let onBorderOpacity: Double = 0.35
        static let onTextOpacity: Double = 0.85
        /// About 16 clear before "Following", the wider pill (0.34.1).
        static let textWidth: CGFloat = 192
    }

    /// Like / liked circle. HTML: right 16.8, top 15.7, 16.5 x 16.5 -> centre x 377.
    enum LikeCircle {
        static let size: CGFloat = 16.5
        /// Songs: the like star (0.35.0), drawn this wide in the circle's place.
        static let starWidth: CGFloat = 18
        static let x: CGFloat = 402 - 16.8 - 16.5
        static let y: CGFloat = 15.7
        static let centreX: CGFloat = 377
        /// Plus: #f4f6f7 at 85% (stroke-opacity .85). Liked: blue circle + dark check (asset colours).
        static let plusOpacity: Double = 0.85
        /// Claude's proposal: 44 x 44 touch area centred on the circle (fits the 48 pt row).
        static let hitSize: CGFloat = 44
    }

    /// Recent searches (Search2.dc.html): shown while the field is empty; songs played from Search.
    /// Rows are the result rows with no dots, a moved like circle and an X.
    enum Recent {
        static let titleSize: CGFloat = 20
        static let titleWeight: Font.Weight = .bold // 700
        static let titlePaddingLeft: CGFloat = 16
        /// Under the content padding (118): title top at y 122, centre about y 134.
        static let titleMarginTop: CGFloat = 4
        /// List starts 12 pt under the title; rows keep the 16 gap (64 pitch).
        static let listMarginTop: CGFloat = 12
        /// 16 clear before the like circle (left edge 321.4) (0.34.1, Nikola; was 242, 3 clear).
        static let textWidth: CGFloat = 229
        /// Like circle (16.5 pt, same top 15.7 as results), centre x 329.7 (Nikola).
        static let likeCentreX: CGFloat = 329.7
        /// X: 12 x 12, lines (1,1)-(11,11) and (11,1)-(1,11), stroke 1.7, round caps, 85% white.
        static let clearSize: CGFloat = 12
        static let clearInset: CGFloat = 1
        static let clearStroke: CGFloat = 1.7
        static let clearOpacity: Double = 0.85
        /// Centre x 377.6 (Nikola); HTML top 18 -> centre y 24.
        static let clearCentreX: CGFloat = 377.6
        static let clearTop: CGFloat = 18
        /// 44 pt touch areas for the like circle and the X.
        static let hitSize: CGFloat = 44
        // Title of the row whose song is the player's current song: AppAccent.color (0.15.0).
    }

    /// Error line under the field when a search fails (Claude's proposal; quiet, no design).
    enum Message {
        static let fontSize: CGFloat = 15
        static let marginTop: CGFloat = 16
        static let sidePadding: CGFloat = 16
    }

    enum Icon {
        /// Same drawing as Now Playing's `add` (circle r10, stroke 2.4).
        static let add = "add"
        static let clear = "clear-x"
    }
}
