import CoreGraphics
import SwiftUI
import UIKit

/// Every value of the Home screen and the dock, from `design/Home-values.md`
/// and, where the table is silent, the code of `design/Home.dc.html` (marked
/// "HTML"). Values marked "Claude's proposal" are not in either file and wait
/// for Nikola's approval. Nothing is rounded; the mockup wins over any skill
/// or plugin advice.
///
/// Canvas: 402 x 874 pt (iPhone 17). All numbers are points. Every x and y is
/// measured from the top-left corner of the SCREEN, not from the safe area.
/// UI strings are not here: they live in `HomeStrings` (one file, translatable).
enum HomeValues {
    static let canvasWidth: CGFloat = 402
    static let canvasHeight: CGFloat = 874

    // MARK: - Colours

    enum Colours {
        static let screenBase = Color(hex: 0x121416)
        /// HTML: page text colour #f4f6f7 (the table's "white" for text).
        static let textMain = Color(hex: 0xF4F6F7)
        /// rgba(244,246,247,0.70)
        static let textSecondary = Color(hex: 0xF4F6F7, opacity: 0.70)
        /// Play/pause in the dock: #fff (HTML: button colour).
        static let playPause = Color(hex: 0xFFFFFF)
        // Selected tab colour: AppAccent.color (0.15.0, one source for the accent).
        static let tabUnselected = Color(hex: 0xF4F6F7)
        /// rgba(8,9,10,0.62)
        static let tabSelectedFill = Color(hex: 0x08090A, opacity: 0.62)
        /// Cover placeholder before the art loads (mini player and lists).
        static let coverPlaceholder = Color(hex: 0x121416)
    }

    // MARK: - Glass (look reference only)

    /// `.glassEffect` is used for every glass shape (same decision as Now Playing).
    /// These are the mockup's CSS glass, kept as reference / fallback only.
    enum Glass {
        static let fill = Color.white.opacity(0.10)
        static let borderWidth: CGFloat = 1
        static let border = Color.white.opacity(0.18)
        /// CSS backdrop-filter blur(24px) saturate(1.6).
        static let blur: CGFloat = 24
        static let saturation: Double = 1.6
    }

    // MARK: - Background (static, no animation)

    enum Background {
        struct Blob {
            let colour: Color
            let size: CGFloat
            /// Top-left of the circle's frame, from the screen's top-left.
            let x: CGFloat
            let y: CGFloat
            let opacity: Double
            /// CSS filter: blur(80px).
            let blur: CGFloat
        }

        /// Teal, 380 pt at (-110, -120), 55%.
        static let teal = Blob(colour: Color(hex: 0x1FA59A), size: 380, x: -110, y: -120, opacity: 0.55, blur: 80)
        /// Violet, 340 pt, right -150, top 260 -> x = 402 + 150 - 340 = 212. 45%.
        static let violet = Blob(colour: Color(hex: 0x5B3CC4), size: 340, x: 212, y: 260, opacity: 0.45, blur: 80)
        static let blobs = [teal, violet]

        /// rgba(10,12,14,0.55) over both blobs.
        static let scrim = Color(hex: 0x0A0C0E, opacity: 0.55)
    }

    /// Behind the dock, over the list, no touches.
    enum BottomFade {
        static let height: CGFloat = 300
        /// 874 - 300.
        static let y: CGFloat = 574
        static let colour = Color(hex: 0x121416)
        static let topOpacity: Double = 0
        static let bottomOpacity: Double = 0.97
        /// CSS: linear-gradient(to top, .97 at 52%, 0 at 100%): solid over the bottom 52%.
        /// As a top-to-bottom SwiftUI gradient: transparent at 0, 0.97 from 0.48 to 1.
        static let solidFromTop: CGFloat = 0.48
    }

    /// Over the content at the top of Home, Search and Library, under the status bar; no touches.
    /// linear-gradient(to bottom, #121416 at 95%, #121416 at 0%), 0,0 402 x 62 (Nikola, 15 Dec).
    enum TopFade {
        static let height: CGFloat = 62
        static let colour = Color(hex: 0x121416)
        static let topOpacity: Double = 0.95
        static let bottomOpacity: Double = 0
    }

    // MARK: - Scrolling content

    enum Content {
        static let paddingTop: CGFloat = 62
        static let paddingBottom: CGFloat = 210
        static let sidePadding: CGFloat = 20
    }

    enum Header {
        static let height: CGFloat = 44
        static let titleSize: CGFloat = 30
        static let titleWeight: Font.Weight = .bold // 700
        static let titleTracking: CGFloat = -0.3
        // The "N" profile button moved to Library (Nikola, 15 Dec): see LibraryValues.Profile.
    }

    enum SectionTitle {
        static let fontSize: CGFloat = 20
        static let fontWeight: Font.Weight = .semibold // 600
        static let marginTop: CGFloat = 26
        static let marginBottom: CGFloat = 12
    }

    /// 0.21.0 Home shelves, from `design/phase5/HomeDemo.html` (direction A, approved 20 Dec).
    enum Shelf {
        /// The small caps line above a title ("THE HITS OF 2026"): 11 semibold, tracking .6, 55 %.
        static let straplineSize: CGFloat = 11
        static let straplineTracking: CGFloat = 0.6
        static let straplineOpacity: Double = 0.55
        static let straplineLineHeight: CGFloat = 14
        static let titleSize: CGFloat = 20
        static let titleLineHeight: CGFloat = 24
        /// Above the strapline, or above the title when there is none.
        static let titleTop: CGFloat = 26
        static let titleBelowStrapline: CGFloat = 2
        static let titleBelow: CGFloat = 12

        // Covers: 150 square, radius 12 (artists round), 14 apart.
        static let cardSize: CGFloat = 150
        static let cardRadius: CGFloat = 12
        static let cardGap: CGFloat = 14
        /// CSS box-shadow 0 8px 12px rgba(0,0,0,.35): SwiftUI radius about half the blur.
        static let shadowY: CGFloat = 8
        static let shadowRadius: CGFloat = 6
        static let shadowOpacity: Double = 0.35
        static let cardTitleSize: CGFloat = 15
        static let cardTitleLineHeight: CGFloat = 18
        static let cardTitleTop: CGFloat = 8
        static let cardSubtitleSize: CGFloat = 13
        static let cardSubtitleLineHeight: CGFloat = 16
        static let cardSubtitleTop: CGFloat = 1

        // Song shelves: pages of 4 rows, 338 wide, 16 apart.
        static let songPageWidth: CGFloat = 338
        static let songPageGap: CGFloat = 16
        static let songRowHeight: CGFloat = 56
        static let songCoverSize: CGFloat = 48
        static let songCoverRadius: CGFloat = 4
        static let songCoverGap: CGFloat = 12
        static let songTitleSize: CGFloat = 15
        static let songTitleLineHeight: CGFloat = 19
        static let songSubtitleSize: CGFloat = 13
        static let songSubtitleLineHeight: CGFloat = 16
        static let songSubtitleTop: CGFloat = 2
        static let songSubtitleOpacity: Double = 0.62
        static let dotsWidth: CGFloat = 32
        static let dotsHeight: CGFloat = 44
        static let dotsOpacity: Double = 0.6

        // Grey shelves while loading: white 8 %, pulsing 55 % <-> 100 % over 1.6 s.
        static let skeletonShelves = 3
        static let skeletonFill: Double = 0.08
        static let skeletonDimOpacity: Double = 0.55
        static let skeletonPulse: Double = 1.6
        static let skeletonTitleHeight: CGFloat = 20

        // Failure (nothing cached): text block from y 330, white Retry pill.
        static let failureTop: CGFloat = 330
        static let failureSidePadding: CGFloat = 40
        static let failureTitleSize: CGFloat = 17
        static let failureDetailSize: CGFloat = 14
        static let failureDetailTop: CGFloat = 6
        static let retryTop: CGFloat = 16
        static let retryHeight: CGFloat = 40
        static let retryPadding: CGFloat = 22
        static let retrySize: CGFloat = 15
        /// #0b0c0d on the white pill.
        static let retryText = Color(hex: 0x0B0C0D)
    }

    /// Debug screen's Recently played (0.21.0, moved off Home): newest songs shown.
    enum RecentlyPlayed {
        static let maxItems = 50
    }

    // MARK: - Dock: expanded

    enum MiniPlayer {
        static let x: CGFloat = 8
        static let y: CGFloat = 730
        static let width: CGFloat = 386
        static let height: CGFloat = 54
        /// Rounded rectangle, NOT a capsule.
        static let cornerRadius: CGFloat = 23

        static let coverSize: CGFloat = 40
        static let coverLeft: CGFloat = 8

        /// Text block starts 57 pt from the bar's left edge (8 + 40 + 9 gap).
        static let textX: CGFloat = 57
        /// HTML: flex gap 9 before the button -> 386 - 57 - 9 - 44 - 6 = 270.
        static let textWidth: CGFloat = 270
        static let lineHeight: CGFloat = 17.2
        static let titleSize: CGFloat = 13
        static let titleWeight: Font.Weight = .medium // 500
        /// Baseline 23 pt below the bar's top (HTML: line box top 9.5, line height 17.2).
        static let titleBaseline: CGFloat = 23
        static let titleLineTop: CGFloat = 9.5
        static let artistSize: CGFloat = 13
        static let artistWeight: Font.Weight = .regular // 400
        /// Baseline 40 pt below the bar's top (HTML: line box top 26.7).
        static let artistBaseline: CGFloat = 40
        static let artistLineTop: CGFloat = 26.7

        /// Play/pause only: 44 x 44 touch area, 6 pt from the right edge -> x 336 in the bar.
        static let buttonSize: CGFloat = 44
        static let buttonRight: CGFloat = 6
    }

    /// Along the bottom edge inside the mini player. Fades out when collapsing.
    enum MiniProgress {
        static let height: CGFloat = 2
        static let track = Color.white.opacity(0.18)
        /// HTML: #f4f6f7 (the table says "white").
        static let fill = Color(hex: 0xF4F6F7)
        /// HTML: border-radius 0 2px 2px 0 on the filled part.
        static let fillEndRadius: CGFloat = 2
        /// HTML: transition opacity .3s.
        static let fadeDuration: Double = 0.3
        /// Redraw interval while playing (same as Now Playing's times). 1 pt of 386 is
        /// 0.26% of the song, so 0.5 s is smooth enough for songs over about 3 min.
        static let refreshInterval: Double = 0.5
    }

    enum PlayPauseIcon {
        static let playBox: CGFloat = 28 // dock-play.svg
        static let pauseBox: CGFloat = 24 // dock-pause.svg
    }

    enum TabBar {
        static let x: CGFloat = 10
        static let y: CGFloat = 794
        static let width: CGFloat = 382
        static let height: CGFloat = 64
        /// Capsule.
        static let cornerRadius: CGFloat = 32
        static let sidePadding: CGFloat = 8
        static let tabGap: CGFloat = 4
        /// (382 - 2 x 8 - 2 x 4) / 3 = 119.333...
        static let tabWidth: CGFloat = (382 - 2 * 8 - 2 * 4) / 3
        static let tabHeight: CGFloat = 52
        static let tabRadius: CGFloat = 26
        static let iconLabelGap: CGFloat = 2
        static let labelSize: CGFloat = 11
        static let labelWeight: Font.Weight = .medium // 500
        /// Gap between the mini player's bottom (784) and the tab bar's top (794).
        static let gapAboveTabBar: CGFloat = 10
    }

    enum TabIcon {
        static let homeBox: CGFloat = 26
        static let searchBox: CGFloat = 26
        static let libraryWidth: CGFloat = 19.7
        static let libraryHeight: CGFloat = 20
    }

    // MARK: - Dock: collapsed

    enum Collapsed {
        static let y: CGFloat = 810
        static let height: CGFloat = 48
        /// Bottom edge 858, same as the expanded tab bar's bottom.
        static let bottom: CGFloat = 858

        static let homeCircleX: CGFloat = 8
        static let libraryCircleX: CGFloat = 346
        static let circleSize: CGFloat = 48

        static let pillX: CGFloat = 64
        static let pillWidth: CGFloat = 270
        static let pillRadius: CGFloat = 24
        static let coverSize: CGFloat = 40
        static let coverLeft: CGFloat = 4
        /// HTML: padding-left 4 + cover 40 + gap 10.5.
        static let textX: CGFloat = 54.5
        /// HTML: 270 - 4 - 40 - 10.5 - 10.5 - 44 - 6 = 155.
        static let textWidth: CGFloat = 155
        static let titleSize: CGFloat = 15
        /// "About 550": between medium (UIFont 0.23) and semibold (0.3), linear midpoint 0.265.
        /// SF is a variable font, so UIFont takes this raw weight. Check on the phone.
        static let titleWeightRaw: CGFloat = 0.265
        static let titleLineHeight: CGFloat = 17
        /// The right 18 pt of the text box fades to transparent.
        static let titleFadeWidth: CGFloat = 18
        static let buttonSize: CGFloat = 44
        static let buttonRight: CGFloat = 6

        /// HTML: hidden circles sit at scale 0.6 and opacity 0.
        static let circleHiddenScale: CGFloat = 0.6
        /// Tab bar when collapsed: opacity 0, scale 0.7.
        static let tabBarHiddenScale: CGFloat = 0.7
    }

    /// Long title in the collapsed pill, from the HTML keyframes:
    /// `mq 5s ease-in-out infinite alternate`, 0-20% at 0, 80-100% at (155 - text width).
    /// CSS applies the easing per keyframe segment, so each 5 s direction is:
    /// 1 s still, 3 s ease-in-out slide, 1 s still. Alternate -> 2 s still at each end.
    /// Titles that fit (<= 155 pt) stay still.
    enum Marquee {
        static let directionDuration: Double = 5
        static let holdFraction: Double = 0.20
        static let slideDuration: Double = 3
        static let holdAtEachEnd: Double = 1
        /// CSS ease-in-out.
        static let easeInOut = (x1: 0.42, y1: 0.0, x2: 0.58, y2: 1.0)
    }

    // MARK: - Collapse rules and motion

    enum Collapse {
        /// Collapse when the offset grows by more than 3 pt since the last scroll event.
        static let downThreshold: CGFloat = 3
        /// Expand when it shrinks by more than 3 pt.
        static let upThreshold: CGFloat = 3
        /// Always expanded while the offset is below 8 pt.
        static let topOffset: CGFloat = 8
        static let duration: Double = 0.4
        /// cubic-bezier(.2, .8, .2, 1), ease out.
        static let curve = (x1: 0.2, y1: 0.8, x2: 0.2, y2: 1.0)
        /// HTML: the two text layers (title + artist / title only) cross-fade in .25 s.
        static let textFadeDuration: Double = 0.25
    }

    // MARK: - Icons (asset names = SVG file names in design/icons/)

    enum Icon {
        static let home = "home"
        static let search = "search"
        static let library = "library"
        static let dockPlay = "dock-play"
        static let dockPause = "dock-pause"
    }

    // MARK: - Data

    enum History {
        /// Claude's proposal: a play counts when sound starts for a queue entry (not on tap,
        /// so failed songs don't count). Kept on the phone, newest 500 songs.
        static let maxStoredSongs = 500
    }
}

extension HomeValues {
    static var animation: Animation {
        .timingCurve(Collapse.curve.x1, Collapse.curve.y1, Collapse.curve.x2, Collapse.curve.y2, duration: Collapse.duration)
    }

    /// 15 pt at weight "about 550".
    static var collapsedTitleFont: Font {
        Font(UIFont.systemFont(ofSize: Collapsed.titleSize, weight: UIFont.Weight(Collapsed.titleWeightRaw)))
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
