import SwiftUI
import UIKit

/// Settings (0.23.0), copied from `design/phase5/SettingsOption2.html`, phone 2c ("Plain black,
/// quiet icons"): plain black, no glow, grey icon squares, centred titles. Points on the
/// 402 x 874 screen.
enum SettingsValues {
    /// Content starts under the back button and the title (`.p2c .sc` padding-top 122).
    static let contentTop: CGFloat = 122
    static let contentBottom: CGFloat = 210

    enum Colours {
        static let text = Color(hex: 0xF4F6F7)
        /// rgba(244,246,247,.55): subtitles, values, section labels.
        static let secondary = Color(hex: 0xF4F6F7, opacity: 0.55)
        /// rgba(244,246,247,.62): row artist lines.
        static let rowSecondary = Color(hex: 0xF4F6F7, opacity: 0.62)
        /// rgba(244,246,247,.6): stat labels, artist plays, "Show all".
        static let muted = Color(hex: 0xF4F6F7, opacity: 0.6)
        /// rgba(244,246,247,.5): footnotes.
        static let foot = Color(hex: 0xF4F6F7, opacity: 0.5)
        /// rgba(244,246,247,.45): version line, chevrons.
        static let faint = Color(hex: 0xF4F6F7, opacity: 0.45)
        /// Groups and stat tiles: white 7% fill, 1 pt white 10% border.
        static let groupFill = Color.white.opacity(0.07)
        static let groupBorder = Color.white.opacity(0.10)
        static let divider = Color.white.opacity(0.10)
        /// The quiet icon squares: white 12%.
        static let iconFill = Color.white.opacity(0.12)
        /// "Clear cache": #ff6b6b.
        static let destructive = Color(uiColor: .systemRed) // as in the menus
        /// The Your listening card: accent -> #2a2f45 at 75%, 140deg.
        static let cardEnd = Color(hex: 0x2A2F45)
        static let cardLabel = Color.white.opacity(0.8)
        static let cardLine = Color.white.opacity(0.85)
    }

    /// Centred page title: 17 semibold, 44 high at y 62, 70 pt clear of each side.
    enum Title {
        static let side: CGFloat = 70
    }

    /// "N" glass circle 72 (letter 30 semibold), "On this iPhone" 13 pt 8 below.
    enum Avatar {
        static let size: CGFloat = 72
        static let letterSize: CGFloat = 30
        static let captionGap: CGFloat = 8
        static let captionSize: CGFloat = 13
    }

    /// The Your listening card: 16 from the sides, radius 24, padding 18; label 13 semibold
    /// upper case (tracking .5), name 28 bold 6 below, line 14 4 below; chevron 16 from the right.
    enum Card {
        static let gapAbove: CGFloat = 22
        static let side: CGFloat = 16
        static let radius: CGFloat = 24
        static let padding: CGFloat = 18
        static let labelSize: CGFloat = 13
        static let nameSize: CGFloat = 28
        static let nameGap: CGFloat = 6
        static let lineSize: CGFloat = 14
        static let lineGap: CGFloat = 4
        static let chevronRight: CGFloat = 16
    }

    /// Grouped cells: 16 from the sides, radius 22; cells at least 52 high, 16 padding, 12 gap;
    /// icon square 30 (radius 8); title 16, subtitle 13 2 below; chevron 8 x 14.
    enum Group {
        static let gapAbove: CGFloat = 22
        static let side: CGFloat = 16
        static let radius: CGFloat = 22
        static let cellHeight: CGFloat = 52
        /// Export backup: title and "Last backup" line.
        static let tallCellHeight: CGFloat = 60
        static let padding: CGFloat = 16
        static let gap: CGFloat = 12
        static let icon: CGFloat = 30
        static let iconRadius: CGFloat = 8
        static let titleSize: CGFloat = 16
        static let subtitleSize: CGFloat = 13
        static let subtitleGap: CGFloat = 2
        static let valueSize: CGFloat = 15
        /// Appearance, moving covers: the chosen row's tick (0.46.0).
        static let checkWidth: CGFloat = 15
        static let chevronWidth: CGFloat = 6.7
        static let chevronWeight: UIImage.SymbolWeight = .bold
        static let chevronBoxWidth: CGFloat = 8
        static let chevronBoxHeight: CGFloat = 14
    }

    /// Playback (0.38.0): a switch's box, its text, 22 to the next box; Crossfade's Length row: 14
    /// between label, slider and "6 s" (36 wide). It opens and closes in 0.35 s.
    enum Playback {
        static let lengthGap: CGFloat = 14
        static let secondsWidth: CGFloat = 36
        static let openDuration: Double = 0.35
    }

    /// Footnote under a group: 12.5, 36 from the sides, 8 below the group.
    enum Foot {
        static let size: CGFloat = 12.5
        static let side: CGFloat = 36
        static let top: CGFloat = 8
    }

    /// Group label ("ACCENT COLOUR"): 13 semibold upper case, tracking .5, 36 from the left, 8 above the group.
    enum GroupLabel {
        static let size: CGFloat = 13
        static let side: CGFloat = 36
        static let gapBelow: CGFloat = 8
    }

    /// "Version 0.23.0 (64)": 12.5, centred, 22 below the group.
    enum Version {
        static let size: CGFloat = 12.5
        static let gapAbove: CGFloat = 22
    }

    /// "Last 30 days" / "All time" (0.44.0): iOS's own switch, 36 high, 14 above the tiles.
    enum Period {
        static let height: CGFloat = 36
        static let side: CGFloat = 16
        static let gapBelow: CGFloat = 14
    }

    /// Your listening: three stat tiles (gap 10, radius 20, padding 14 / 12, value 24 bold, label 12.5).
    enum Stats {
        static let gap: CGFloat = 10
        static let side: CGFloat = 16
        static let radius: CGFloat = 20
        static let padding: CGFloat = 14
        static let paddingBottom: CGFloat = 12
        static let valueSize: CGFloat = 24
        static let labelSize: CGFloat = 12.5
    }

    /// Section titles: 20 semibold, 20 from the left, 24 above, 10 below; "Show all" 13 medium.
    enum Section {
        static let size: CGFloat = 20
        static let side: CGFloat = 20
        static let gapAbove: CGFloat = 24
        static let gapBelow: CGFloat = 10
        static let moreSize: CGFloat = 13
    }

    /// Song rows: 56 high, 20 from the sides, gap 12; cover 48 (radius 4); number column 20
    /// (15 semibold); title 15, artist 13 2 below; plays 13.
    enum Row {
        static let height: CGFloat = 56
        static let side: CGFloat = 20
        static let gap: CGFloat = 12
        static let cover: CGFloat = 48
        static let coverRadius: CGFloat = 4
        static let numberWidth: CGFloat = 20
        static let numberSize: CGFloat = 15
        static let titleSize: CGFloat = 15
        static let artistSize: CGFloat = 13
        static let artistGap: CGFloat = 2
        static let countSize: CGFloat = 13
        static let recentShown = 5
        static let mostShown = 5
    }

    /// Top artists: round tiles 96 (the cover of their most played song), gap 14, 20 from the
    /// sides; name 14 semibold 8 below, plays 12.5.
    enum ArtistTile {
        static let size: CGFloat = 96
        static let gap: CGFloat = 14
        static let side: CGFloat = 20
        static let nameSize: CGFloat = 14
        static let nameGap: CGFloat = 8
        static let playsSize: CGFloat = 12.5
        static let shown = 10
    }

    /// App icon picker (0.28.0, `design/phase5/AppIconDemo.html`): icons 44, gap 18, padding 14 / 18;
    /// the same ring as the accent swatches. 24 above the label.
    enum IconPicker {
        static let gapAbove: CGFloat = 24
        static let size: CGFloat = 44
        static let radius: CGFloat = 10
        static let gap: CGFloat = 18
        static let vertical: CGFloat = 14
        static let horizontal: CGFloat = 18
    }

    /// Accent swatches: 30 round, gap 12, padding 12 / 14 / 16; selected ring 2 pt, 5 outside.
    enum Swatch {
        static let size: CGFloat = 30
        static let gap: CGFloat = 11 // 12 until 0.34.6; eight swatches since 0.35.0
        static let top: CGFloat = 12
        static let bottom: CGFloat = 14
        static let side: CGFloat = 16
        static let ring: CGFloat = 2
        static let ringOutside: CGFloat = 5
        /// The own colour in the middle of the wheel: 18 wide, a dark ring of 2 around it (0.38.0).
        static let ownSize: CGFloat = 18
        static let ownRing: CGFloat = 2
        /// The group's fill on black.
        static let ownRingColour = Color(hex: 0x121212)
        /// The own colour's wheel.
        static let wheel: [Color] = ([0xE07F7F, 0xE0D07F, 0x7FE0A0, 0x7FC8E0, 0x9A7FE0, 0xE07FC8, 0xE07F7F] as [UInt32])
            .map { Color(hex: $0) }

        /// A swatch's colour from its stored hex ("7FA8E0").
        static func colour(_ hex: String) -> Color {
            Color(hex: AccentHex.parse(hex) ?? 0)
        }
    }
}

private extension Color {
    /// sRGB colour from 0xRRGGBB.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}
