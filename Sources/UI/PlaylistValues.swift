import CoreGraphics
import SwiftUI

/// Every value of the Liked songs page, from Nikola's brief (16 Dec) and `design/Playlist.dc.html`
/// (top), `design/LikedFind.dc.html` (Find shown), `design/LikedScrolled.dc.html` (scrolled)
/// (marked "HTML"). Nothing is rounded; the brief wins over the boards. Canvas 402 x 874 pt;
/// x and y are measured from the screen's top-left, y in scroll content unless marked "pinned".
/// Background, fades, text colours and the explicit badge come from `HomeValues` / `SearchValues`.
/// Strings live in `PlaylistStrings`.
enum PlaylistValues {
    enum Colours {
        static let text = Color(hex: 0xF4F6F7)
        /// Count under the title: rgba(244,246,247,0.6).
        static let count = Color(hex: 0xF4F6F7, opacity: 0.6)
        /// Row subtitle: rgba(244,246,247,0.7).
        static let subtitle = Color(hex: 0xF4F6F7, opacity: 0.7)
        /// Current song's title (accent).
        static let accent = Color(hex: 0x7FA8E0)
        /// Play pill fill #f4f6f7, its triangle and text #121416.
        static let playFill = Color(hex: 0xF4F6F7)
        static let playInk = Color(hex: 0x121416)
        /// "Add songs" square: rgba(255,255,255,0.10); its plus rgba(244,246,247,0.75).
        static let addSquare = Color(hex: 0xFFFFFF, opacity: 0.10)
        static let addPlus = Color(hex: 0xF4F6F7, opacity: 0.75)
        /// Row dots rgba(244,246,247,0.6); separator rgba(255,255,255,0.10).
        static let dots = Color(hex: 0xF4F6F7, opacity: 0.6)
        static let separator = Color(hex: 0xFFFFFF, opacity: 0.10)
        /// Scrolled header band: rgba(18,20,22,0.62) over the blur.
        static let headerTint = Color(hex: 0x121416, opacity: 0.62)
    }

    /// Pinned: stays at the same place in every state.
    enum Back {
        static let x: CGFloat = 16
        static let y: CGFloat = 62
        static let size: CGFloat = 44
        /// Chevron 12 x 20, stroke 2.4, round caps and joins (brief; the board's is smaller).
        static let chevronWidth: CGFloat = 12
        static let chevronHeight: CGFloat = 20
        static let chevronStroke: CGFloat = 2.4
    }

    enum Title {
        static let top: CGFloat = 114.5
        static let size: CGFloat = 24
        static let weight: Font.Weight = .bold // 700
        static let lineHeight: CGFloat = 29
        static let tracking: CGFloat = -0.2
        /// Count: 14 pt, line height 17, top 143.5.
        static let countTop: CGFloat = 143.5
        static let countSize: CGFloat = 14
        static let countLineHeight: CGFloat = 17
    }

    /// Action row (brief: top 176.2 = the Play pill; the 44 circles sit 2 lower, HTML 178.2).
    enum Actions {
        static let top: CGFloat = 176.2
        static let circleSize: CGFloat = 44
        static let circleTop: CGFloat = 178.2
        static let shuffleX: CGFloat = 65
        /// The app's shuffle icon at the board's size.
        static let shuffleIconWidth: CGFloat = 23.29
        static let shuffleIconHeight: CGFloat = 20.66
        static let playX: CGFloat = 127
        static let playWidth: CGFloat = 148
        static let playHeight: CGFloat = 48
        static let playTextSize: CGFloat = 17
        static let playTextWeight: Font.Weight = .semibold // 600
        /// The app's play icon at 22 x 22, gap 12 to the text.
        static let playIconSize: CGFloat = 22
        static let playGap: CGFloat = 12
        static let downloadX: CGFloat = 292.8
        /// Drawn arrow (no app icon): 24 box, line (12,4)-(12,19), head 6,13 -> 12,19 -> 18,13, stroke 1.8.
        static let downloadIconSize: CGFloat = 24
        static let downloadStroke: CGFloat = 1.8
    }

    /// Mood chips: inert, scroll sideways.
    enum Chips {
        static let top: CGFloat = 246.5
        static let height: CGFloat = 32
        static let textSize: CGFloat = 16
        static let gap: CGFloat = 8
        static let paddingH: CGFloat = 15
        static let sidePadding: CGFloat = 16
    }

    /// "Add songs" row: inert.
    enum AddSongs {
        static let top: CGFloat = 294.4
        static let paddingLeft: CGFloat = 16
        static let squareSize: CGFloat = 48
        /// Plus: 22 box, lines (12,3)-(12,21) and (3,12)-(21,12) in 24, stroke 1.8.
        static let plusSize: CGFloat = 22
        static let plusStroke: CGFloat = 1.8
        static let textGap: CGFloat = 12
        static let textSize: CGFloat = 16
    }

    /// Song rows (HTML): 48 pt row + 16 gap = 64 pitch.
    enum Rows {
        static let top: CGFloat = 358.4
        static let height: CGFloat = 48
        static let gap: CGFloat = 16
        static let paddingLeft: CGFloat = 16
        static let coverSize: CGFloat = 48
        static let coverRadius: CGFloat = 4
        static let textX: CGFloat = 76
        /// margin-right 56 -> 402 - 76 - 56.
        static let textWidth: CGFloat = 270
        static let titleSize: CGFloat = 16
        static let titleLineHeight: CGFloat = 17
        static let titleTop: CGFloat = 6.7
        static let subtitleSize: CGFloat = 14
        static let subtitleLineHeight: CGFloat = 16
        static let subtitleTop: CGFloat = 27.3
        /// Dots 16.3 x 4 at right 16.85, top 22.
        static let dotsWidth: CGFloat = 16.3
        static let dotsHeight: CGFloat = 4
        static let dotsX: CGFloat = 402 - 16.85 - 16.3
        static let dotsY: CGFloat = 22
        /// Hairline from x 76 to 386, its bottom 8 pt below the row.
        static let separatorX: CGFloat = 76
        static let separatorWidth: CGFloat = 310
        static let separatorHeight: CGFloat = 1
        static let separatorY: CGFloat = 48 + 8 - 1
    }

    /// Find bar (LikedFind): shown only after a pull past the top; content moves down 72.
    enum Find {
        static let x: CGFloat = 16
        static let top: CGFloat = 122
        static let width: CGFloat = 370
        static let height: CGFloat = 35
        static let radius: CGFloat = 18
        static let paddingH: CGFloat = 12
        static let gap: CGFloat = 8
        /// The app's search icon (dock) at 22.
        static let iconSize: CGFloat = 22
        static let textSize: CGFloat = 16
        static let textWeight: Font.Weight = .semibold // 600
        static let shift: CGFloat = 72
        /// Claude's default (approved): pull 35 pt past the top (the bar's height) to show it.
        static let pullToShow: CGFloat = 35
    }

    /// Scrolled header (LikedScrolled): pinned blur band and small title.
    enum Header {
        static let height: CGFloat = 120
        /// Mask: opaque to 72% of the height, then fades out.
        static let maskSolidTo: Double = 0.72
        /// HTML: top 73, 17 bold, line height 21 -> centre 83.5 (back button centre 84).
        static let titleTop: CGFloat = 73
        static let titleSize: CGFloat = 17
        static let titleWeight: Font.Weight = .bold
        static let titleLineHeight: CGFloat = 21
        /// Claude's default (approved): shown once the big title's bottom (143.5) passes the
        /// band's bottom (120), i.e. 23.5 pt of scroll (+72 with Find shown).
        static let showAfter: CGFloat = 143.5 - 120
        static let fadeDuration: Double = 0.2
    }

    enum Content {
        /// Same as the other tabs: the last row clears the dock.
        static let paddingBottom: CGFloat = 210
    }

    enum Icon {
        static let shuffle = "shuffle"
        static let play = "play"
        static let search = "search"
        static let more = "row-more"
    }
}

private extension Color {
    /// sRGB colour from 0xRRGGBB.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity)
    }
}
