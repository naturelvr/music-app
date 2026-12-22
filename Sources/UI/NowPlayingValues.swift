import CoreGraphics
import SwiftUI

/// Every value of the Now Playing screen, from `design/NowPlaying-values.md`
/// (FINAL, approved by Nikola) and, where the table points to it, the code of
/// `design/NowPlaying.dc.html`. Nikola's decisions of 15 Dec are marked
/// "Nikola". Nothing here is rounded or "cleaned up"; the mockup wins over any
/// skill or plugin advice.
///
/// Canvas: 402 x 874 pt (iPhone 17). All numbers are points. Every x and y is
/// measured from the top-left corner of the SCREEN, not from the safe area:
/// the mockup does not draw the status bar or home indicator.
enum NowPlayingValues {
    static let canvasWidth: CGFloat = 402
    static let canvasHeight: CGFloat = 874

    // MARK: - Colours

    enum Colours {
        static let screenBase = Color(hex: 0x121416)
        static let textMain = Color(hex: 0xF4F6F7)
        /// Artist, times: rgba(244,246,247,0.70)
        static let textSecondary = Color(hex: 0xF4F6F7, opacity: 0.70)
        /// Bottom icons: #f4f6f7 at 85%
        static let bottomIcons = Color(hex: 0xF4F6F7, opacity: 0.85)
        /// Lyrics icon at 70%, on purpose (more white area, looked brighter).
        /// Applied as tint; the asset copy has its own opacity style removed (Nikola).
        static let lyricsIcon = Color(hex: 0xF4F6F7, opacity: 0.70)
        static let transportIcons = Color(hex: 0xFFFFFF)
        /// Add icon (not-added state): #ffffff (HTML: button colour).
        static let addIcon = Color(hex: 0xFFFFFF)
        static let addedCheck = Color(hex: 0xFF7A93)
        static let progressTrack = Color.white.opacity(0.22)
        static let progressFill = Color.white.opacity(0.95)
        static let explicitBadgeFill = Color(hex: 0xF4F6F7, opacity: 0.62)
        static let explicitBadgeLetter = Color(hex: 0x14181B)
        static let backgroundScrim = Color(hex: 0x0A0C0E, opacity: 0.5)
    }

    // MARK: - Glass circle buttons

    /// Nikola: iOS 26 Liquid Glass (`.glassEffect`) first. The values below are
    /// the mockup's CSS glass, kept for the fallback
    /// (`.ultraThinMaterial` + fill + border) if Liquid Glass looks clearly different.
    enum Glass {
        static let fill = Color.white.opacity(0.12)
        static let borderWidth: CGFloat = 1
        static let border = Color.white.opacity(0.22)
        /// CSS backdrop-filter blur(24px) saturate(1.6); no exact public iOS equivalent.
        static let blur: CGFloat = 24
        static let saturation: Double = 1.6
    }

    // MARK: - Background (animated)

    enum Background {
        /// CSS filter: blur(70px) on each circle.
        static let circleBlur: CGFloat = 70
        /// Colours cross-fade over 1.2 s when the song changes (HTML: `transition: background 1.2s ease`,
        /// CSS `ease` = cubic-bezier(0.25, 0.1, 0.25, 1)).
        static let colourCrossFade: Double = 1.2
        /// Nikola: drift capped at 30 fps.
        static let maxFramesPerSecond: Double = 30
        /// CSS `ease-in-out` = cubic-bezier(0.42, 0, 0.58, 1), applied per keyframe segment.
        static let easeInOut = (x1: 0.42, y1: 0.0, x2: 0.58, y2: 1.0)
        /// Base duration (HTML prop `speed`, default 28 s). d2 = round(28 x 1.3) = 36, d3 = round(28 x 1.7) = 48.
        static let baseDuration: Double = 28

        struct Keyframe {
            let x: CGFloat
            let y: CGFloat
            let scale: CGFloat
        }

        struct DriftCircle {
            let size: CGFloat
            /// Top-left of the circle's frame, from the screen's top-left.
            let x: CGFloat
            let y: CGFloat
            let opacity: Double
            let duration: Double
            /// 0%, 50%, 100%; played forwards then backwards (alternate), infinite.
            /// Transform origin: centre of the circle (CSS default).
            let keyframes: [Keyframe]
        }

        /// c1. Table: 380 pt, top 380, left -100, opacity 0.8. HTML keyframes dcA.
        static let circle1 = DriftCircle(
            size: 380, x: -100, y: 380, opacity: 0.8, duration: 28,
            keyframes: [
                Keyframe(x: 0, y: 0, scale: 1),
                Keyframe(x: 70, y: 60, scale: 1.18),
                Keyframe(x: -30, y: 130, scale: 0.95),
            ])

        /// c2. Table: 340 pt, top 480, right -130 -> x = 402 + 130 - 340 = 192. Opacity 0.75. HTML keyframes dcB.
        static let circle2 = DriftCircle(
            size: 340, x: 192, y: 480, opacity: 0.75, duration: 36,
            keyframes: [
                Keyframe(x: 0, y: 0, scale: 1.05),
                Keyframe(x: -90, y: -50, scale: 0.9),
                Keyframe(x: -20, y: -120, scale: 1.2),
            ])

        /// c3. Table: 360 pt, bottom -130, left 60 -> y = 874 + 130 - 360 = 644. Opacity 0.75. HTML keyframes dcC.
        static let circle3 = DriftCircle(
            size: 360, x: 60, y: 644, opacity: 0.75, duration: 48,
            keyframes: [
                Keyframe(x: 0, y: 0, scale: 0.95),
                Keyframe(x: 110, y: -60, scale: 1.15),
                Keyframe(x: 150, y: -20, scale: 1),
            ])

        static let circles = [circle1, circle2, circle3]
    }

    // MARK: - Cover colours (Nikola's rule, not from the mockup)

    enum CoverColours {
        /// Nikola (16 Dec): neutral blue-grey, used only if extraction fails completely.
        /// Exempt from the minimum saturation on purpose (meant to be neutral).
        static let fallbackC1 = Color(hex: 0x8A97A6)
        static let fallbackC2 = Color(hex: 0x5F6F85)
        static let fallbackC3 = Color(hex: 0x4D5D70)
        /// Nikola (16 Dec): HSB saturation at least 0.5, brightness kept in 0.45...0.85.
        static let minimumSaturation: Double = 0.5
        static let brightnessRange: ClosedRange<Double> = 0.45...0.85
        /// Proposed by Claude, approved with the file: two colours count as "distinct" if their hues are at least 30° apart
        /// (or, for near-grey colours, their brightness differs by at least 0.15).
        static let minimumHueDistance: Double = 30
        static let minimumBrightnessDistance: Double = 0.15
        /// Nikola (16 Dec): grey or very low-colour art keeps its own desaturated colours
        /// (brightness range still applies, no saturation boost).
        /// Art counts as "very low-colour" when pixels with saturation 0.15 or more cover less
        /// than 10% of the art (Claude's proposal; Nikola 16 Dec: fine as the starting limit,
        /// tune on real covers with the logged share).
        static let lowColourSaturation: Double = 0.15
        static let lowColourShare: Double = 0.10
        /// Nikola: near-black and near-white pixels never count as colourful (saturation unreliable).
        static let ignoreBelowBrightness: Double = 0.15
        static let ignoreAboveBrightness: Double = 0.95
    }

    // MARK: - Cover (full bleed)

    enum Cover {
        static let x: CGFloat = 0
        static let y: CGFloat = 0
        static let width: CGFloat = 402
        static let height: CGFloat = 540
        /// Mask: opaque until 60% of the height, transparent at 100%.
        static let fadeStart: CGFloat = 0.60
        static let fadeEnd: CGFloat = 1.00
        /// Requested art size: 540 pt x 3 (screen scale) = 1620 px; cropped to fill.
        static let requestPixels = 1620
    }

    // MARK: - Top bar

    enum Close {
        static let x: CGFloat = 14
        static let y: CGFloat = 64
        static let size: CGFloat = 44
        static let cornerRadius: CGFloat = 22
        static let iconSize: CGFloat = 26
        static let iconStroke: CGFloat = 3 // in the SVG
    }

    enum ContextTitle {
        static let y: CGFloat = 64
        static let height: CGFloat = 44
        /// HTML: left 70, right 70 -> width 402 - 140 = 262, centred.
        static let x: CGFloat = 70
        static let width: CGFloat = 262
        static let fontSize: CGFloat = 16
        static let fontWeight: Font.Weight = .semibold // 600
    }

    enum More {
        static let x: CGFloat = 344
        static let y: CGFloat = 64
        static let size: CGFloat = 44
        static let cornerRadius: CGFloat = 22
        static let iconSize: CGFloat = 22
    }

    // MARK: - Title block

    enum SongTitle {
        static let x: CGFloat = 25
        static let y: CGFloat = 576
        /// Right limit 80 pt from the edge -> width 402 - 25 - 80 = 297.
        static let width: CGFloat = 297
        static let fontSize: CGFloat = 28
        static let fontWeight: Font.Weight = .semibold // 600
        static let lineHeight: CGFloat = 34
        // One line, ellipsis at the end.
    }

    enum ArtistRow {
        /// Under the title, +2 pt -> y = 576 + 34 + 2 = 612.
        static let gapBelowTitle: CGFloat = 2
        static let y: CGFloat = 612
        static let x: CGFloat = 25
        static let width: CGFloat = 297 // same right limit as the title (HTML: one container)
        static let fontSize: CGFloat = 16
        static let fontWeight: Font.Weight = .regular // 400
        static let lineHeight: CGFloat = 22
        /// Gap between the E badge and the artist name.
        static let badgeGap: CGFloat = 8
    }

    enum ExplicitBadge {
        static let size: CGFloat = 13
        static let cornerRadius: CGFloat = 2.5
        static let letter = "E"
        static let fontSize: CGFloat = 9
        static let fontWeight: Font.Weight = .bold // 700
        static let lineHeight: CGFloat = 13
    }

    enum AddButton {
        static let x: CGFloat = 341
        static let y: CGFloat = 584
        static let hitSize: CGFloat = 44
        static let iconSize: CGFloat = 32
        static let addStroke: CGFloat = 2.4 // in add.svg
        static let addedStroke: CGFloat = 1.8 // in added.svg
    }

    // MARK: - Progress

    enum Progress {
        static let x: CGFloat = 25
        static let y: CGFloat = 654
        /// x 25 to 377 -> 352.
        static let width: CGFloat = 352
        static let height: CGFloat = 7
        static let cornerRadius: CGFloat = 4
        /// Nikola: while dragging the bar thickens to "about 12" pt with a spring; no knob; seek on release.
        /// Spring parameters were not given: SwiftUI's default `.spring` unless Nikola sets them.
        /// Open: does it grow around its centre line or downwards from y 654? (assumed: centre)
        static let draggingHeight: CGFloat = 12
        /// Nikola: fully round while dragging (12 / 2).
        static let draggingCornerRadius: CGFloat = 6
        /// Loading sign (0.26.0, PlayerDemo "Moving bar"): a light 120 wide, 1.3 s from end to end.
        static let sweepWidth: CGFloat = 120
        static let sweepDuration: Double = 1.3
        static let sweepOpacity: Double = 0.75
    }

    enum Times {
        static let y: CGFloat = 670
        static let leftX: CGFloat = 25
        static let rightInset: CGFloat = 25
        static let fontSize: CGFloat = 13
        static let fontWeight: Font.Weight = .regular // 400
        /// Nikola: 16 pt.
        static let lineHeight: CGFloat = 16
        // Elapsed on the left; remaining, negative ("-2:19"), on the right.
    }

    // MARK: - Transport row

    enum Transport {
        static let y: CGFloat = 710
        static let buttonSize: CGFloat = 56

        static let shuffleX: CGFloat = 8
        static let shuffleIconWidth: CGFloat = 23.29
        static let shuffleIconHeight: CGFloat = 20.66
        static let shuffleLine: CGFloat = 2.625 // in the SVG

        static let previousX: CGFloat = 85
        static let previousIconSize: CGFloat = 50

        static let playPauseX: CGFloat = 166
        static let playPauseY: CGFloat = 703
        static let playPauseWidth: CGFloat = 74
        static let playPauseHeight: CGFloat = 70
        static let pauseIconSize: CGFloat = 38
        static let playIconSize: CGFloat = 48
        /// Retry (SF Symbol), and play dimmed where trying again can't help (0.26.0).
        static let retryIconSize: CGFloat = 34
        static let offOpacity: Double = 0.3

        static let nextX: CGFloat = 261
        static let nextIconSize: CGFloat = 50

        static let repeatX: CGFloat = 338
        static let repeatIconSize: CGFloat = 25.43
        static let repeatLine: CGFloat = 2.48 // in the SVG (= 2.625 pt in the 24 grid scale)
    }

    // MARK: - Bottom row

    enum BottomRow {
        static let y: CGFloat = 794
        static let hitSize: CGFloat = 52

        static let lyricsX: CGFloat = 54
        static let lyricsIconSize: CGFloat = 30
        /// No lyrics for this song (0.26.0); on top of the icon's own 70%.
        static let noLyricsOpacity: Double = 0.36

        static let outputX: CGFloat = 175
        static let outputIconWidth: CGFloat = 28
        static let outputIconHeight: CGFloat = 23.3

        static let queueX: CGFloat = 297
        static let queueIconSize: CGFloat = 30
    }

    // MARK: - Icons (asset names = SVG file names in design/icons/)

    enum Icon {
        static let add = "add"
        static let added = "added"
        static let chevronDown = "chevron-down"
        static let lyrics = "lyrics"
        /// Filled lyrics icon while lyrics are open (0.17.0, LyricsDemo), original colours.
        static let lyricsOn = "lyrics-on"
        static let more = "more"
        static let next = "next"
        static let outputDevice = "output-device"
        static let pause = "pause"
        static let play = "play"
        static let previous = "previous"
        static let queue = "queue"
        static let `repeat` = "repeat"
        static let shuffle = "shuffle"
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
