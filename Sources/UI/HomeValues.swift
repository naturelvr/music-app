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
        /// Plain black behind Home, Search, Library, Liked songs and My playlist (0.22.0, 2d).
        static let appBackground = Color.black
        /// HTML: page text colour #f4f6f7 (the table's "white" for text).
        static let textMain = Color(hex: 0xF4F6F7)
        /// rgba(244,246,247,0.70)
        static let textSecondary = Color(hex: 0xF4F6F7, opacity: 0.70)
        /// Play/pause in the dock: #fff (HTML: button colour).
        static let playPause = Color(hex: 0xFFFFFF)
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

    /// Top edge of Home, Search, Library, Liked songs and My playlist, under the status bar; no
    /// touches. 0.22.0 (2d): a soft blur + black that both fade out downwards (was a solid
    /// #121416 95% -> 0 gradient, Nikola 15 Dec).
    enum TopFade {
        static let height: CGFloat = 62
        static let colour = Color.black
        /// Black over the blur at the top.
        static let topOpacity: Double = 0.45
        /// The band is full strength down to this fraction, then fades to nothing.
        static let solidTo: CGFloat = 0.45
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

    // MARK: - Mini player

    /// The mini player in the native tab bar's accessory (0.22.0, 2d, after Apple Music). The
    /// system sizes and places the capsule; these are its contents.
    enum Accessory {
        static let gap: CGFloat = 10
        static let coverSize: CGFloat = 34
        static let inlineCoverSize: CGFloat = 28
        /// Square with rounded corners, not a circle.
        static let coverRadius: CGFloat = 6
        static let skipSize: CGFloat = 17
        static let paddingLeft: CGFloat = 8
        static let paddingRight: CGFloat = 4
    }

    enum MiniPlayer {
        static let titleSize: CGFloat = 13
        static let titleWeight: Font.Weight = .medium // 500
        static let artistSize: CGFloat = 13
        static let artistWeight: Font.Weight = .regular // 400
        /// Play / pause and skip: 44 x 44 touch area.
        static let buttonSize: CGFloat = 44
    }

    enum PlayPauseIcon {
        static let playBox: CGFloat = 28 // dock-play.svg
        static let pauseBox: CGFloat = 24 // dock-pause.svg
        /// Retry (SF Symbol), and play dimmed where trying again can't help (0.26.0).
        static let retrySize: CGFloat = 20
        static let offOpacity: Double = 0.3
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
