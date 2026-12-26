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
        /// Lyrics, device, queue: #f4f6f7 at 85%
        static let bottomIcons = Color(hex: 0xF4F6F7, opacity: 0.85)
        /// The line at the top (0.35.0).
        static let topLine = Color.white.opacity(0.45)
        static let transportIcons = Color(hex: 0xFFFFFF)
        static let progressTrack = Color.white.opacity(0.22)
        static let backgroundScrim = Color(hex: 0x0A0C0E, opacity: 0.5)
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
        /// Glass (0.47.0): the cover stays sharp a little longer.
        static let glassFadeStart: CGFloat = 0.74
        /// Full screen (0.47.0): of the screen's height.
        static let fullFadeStart: CGFloat = 0.56
        static let fullFadeEnd: CGFloat = 0.74
        /// Requested art size: 540 pt x 3 (screen scale) = 1620 px; cropped to fill.
        static let requestPixels = 1620
    }

    // MARK: - Top line (0.35.0)

    /// In place of the close button and the queue's name; a tap closes the player.
    enum TopLine {
        static let centreX: CGFloat = 201
        static let centreY: CGFloat = 62
        static let width: CGFloat = 61
        static let height: CGFloat = 4.5
        static let hitWidth: CGFloat = 140
        static let hitHeight: CGFloat = 44
    }

    // MARK: - Title block

    enum SongTitle {
        static let x: CGFloat = 25
        static let y: CGFloat = 576
        /// Ends before the star; the same width in the lyrics header, so the text is never cut
        /// differently while it moves (0.35.0).
        static let width: CGFloat = 250
        static let fontSize: CGFloat = 28
        static let fontWeight: Font.Weight = .semibold // 600
        static let lineHeight: CGFloat = 34
        // One line, ellipsis at the end.
    }

    enum ArtistRow {
        /// Under the title, +2 pt -> y = 576 + 34 + 2 = 612.
        static let y: CGFloat = 612
        static let x: CGFloat = 25
        static let width: CGFloat = 250 // same right limit as the title
        /// Highlight colour at 80% (0.35.0).
        static let opacity: Double = 0.8
        static let fontSize: CGFloat = 16
        static let fontWeight: Font.Weight = .regular // 400
        static let lineHeight: CGFloat = 22
    }

    /// Star and three dots (0.35.0): no circles, 44 pt touch areas.
    enum Actions {
        static let centreY: CGFloat = 606
        static let starX: CGFloat = 302.8
        static let starWidth: CGFloat = 23.2
        static let dotsX: CGFloat = 352.6
        static let dotsWidth: CGFloat = 19.2
        static let hitSize: CGFloat = 44
    }

    // MARK: - Progress

    enum Progress {
        static let x: CGFloat = 25
        static let y: CGFloat = 654
        /// x 25 to 377 -> 352.
        static let width: CGFloat = 352
        static let height: CGFloat = 7
        static let cornerRadius: CGFloat = 4
        /// As on iOS's lock screen (0.39.0, measured from Nikola's recording): while a finger is on it the bar
        /// is 12 pt, around its centre line, fully round, no knob; the times go to full opacity.
        static let heldHeight: CGFloat = 12
        static let heldChange: Double = 0.2
        static let hitHeight: CGFloat = 44
        /// The fill moves about 2 pt a second: more pictures a second show nothing more.
        static let maxFramesPerSecond: Double = 30
        /// Loading sign (0.26.0, PlayerDemo "Moving bar"): a light 120 wide, 1.3 s from end to end.
        static let sweepWidth: CGFloat = 120
        static let sweepDuration: Double = 1.3
        static let sweepOpacity: Double = 0.75
    }

    /// While the DJ mixes two songs (0.48.0, demo `48-1-mixing.html`, after Apple Music).
    enum Mixing {
        /// Bar and "Mixing" come and go.
        static let barFade: Double = 0.6
        static let textFade: Double = 0.4
        /// The glow around the played part: how far (CSS blur / 2) and how strong.
        static let glow: [(radius: CGFloat, opacity: Double)] = [(3, 1), (7, 0.6), (13, 0.35)]
        static let glowBrighter: Double = 0.1
        /// One round of the moving light, the glow's breath and the shine over "Mixing".
        static let round: Double = 2.2
        /// The light: this share of the played part, from before its start to past its end.
        static let lightShare: CGFloat = 0.45
        static let lightFrom: CGFloat = -1.1
        static let lightTo: CGFloat = 3.3
        static let y: CGFloat = 669
        static let fontWeight: Font.Weight = .semibold
        static let shine: Double = 0.38
        static let textGlow: (radius: CGFloat, opacity: Double) = (2.5, 0.55)
        /// Comes from this much lower.
        static let rise: CGFloat = 2
        static let timesOpacity: Double = 0.4
    }

    enum Times {
        static let y: CGFloat = 670
        static let leftX: CGFloat = 25
        static let rightInset: CGFloat = 25
        static let fontSize: CGFloat = 13
        static let fontWeight: Font.Weight = .regular // 400
        /// Nikola: 16 pt.
        static let lineHeight: CGFloat = 16
        /// Highlight colour at 65% (0.35.0); full while a finger is on the bar, and back a moment later (0.39.0).
        static let opacity: Double = 0.65
        static let heldFade: Double = 0.15
        static let heldFadeBackDelay: Double = 0.3
        // Elapsed on the left; remaining, negative ("-2:19"), on the right.
    }

    // MARK: - Transport row

    /// Apple's icons and spacing (0.35.0): centres and drawn widths.
    enum Transport {
        static let centreY: CGFloat = 738
        static let hitWidth: CGFloat = 80
        static let hitHeight: CGFloat = 70

        static let previousX: CGFloat = 91.5
        static let nextX: CGFloat = 310.5
        static let skipWidth: CGFloat = 40.5

        static let playPauseX: CGFloat = 201
        static let pauseWidth: CGFloat = 30.5
        static let playWidth: CGFloat = 35
        /// The triangle sits 2 pt to the right.
        static let playShift: CGFloat = 2
        /// Retry, and play dimmed where trying again can't help (0.26.0).
        static let retryIconSize: CGFloat = 34
        static let offOpacity: Double = 0.3
    }

    /// Measured from recordings of Apple Music (0.35.0).
    enum Motion {
        /// Play / pause, star: the old icon shrinks and fades in 0.13 s, the new one springs up.
        static let swapScale: CGFloat = 0.35
        static let swapOut: Double = 0.13
        static let swapResponse: Double = 0.46
        static let swapDamping: Double = 0.6
        /// Soft circle behind a tapped button, 0.4 s in all.
        static let flashSize: CGFloat = 68
        static let flashOpacity: Double = 0.15
        static let flashIn: Double = 0.08
        static let flashOut: Double = 0.32
        /// Previous and next (Claude's guess).
        static let dipScale: CGFloat = 0.8
        static let dipDown: Double = 0.09
        /// The highlight colour changes with the song.
        static let highlightFade: Double = 0.35
        /// Song change (0.37.1, "Quick" in `song-change-demo.html`): the cover blends, the name fades out and in.
        static let coverBlend: Double = 0.6
        static let nameOut: Double = 0.18
        static let nameIn: Double = 0.32
        /// Seconds into a song before the next cover is fetched.
        static let nextCoverAfter: Double = 5
        /// Song change with a slow connection: after this many seconds the small cover shows instead of the
        /// last song's (0.39.0).
        static let earlyCoverAfter: Double = 0.6
    }

    // MARK: - Bottom row

    enum BottomRow {
        static let centreY: CGFloat = 820
        static let hitSize: CGFloat = 52
        static let lyricsX: CGFloat = 83.7
        static let lyricsWidth: CGFloat = 23
        /// No lyrics for this song (0.26.0).
        static let noLyricsOpacity: Double = 0.36
        static let outputX: CGFloat = 201
        static let outputWidth: CGFloat = 20.9
        static let queueX: CGFloat = 318
        static let queueWidth: CGFloat = 20.7
        /// Lit circle behind the lyrics icon while lyrics are open.
        static let litSize: CGFloat = 39
        static let litFade: Double = 0.2
        /// In the circle, while the laptop plays (0.59.0).
        static let laptopWidth: CGFloat = 24
    }

    /// Which device plays (0.59.0).
    enum DeviceMenu {
        static let width: CGFloat = 250
        static let left: CGFloat = 76
        static let bottom: CGFloat = 84
        static let radius: CGFloat = 30
        static let padding: CGFloat = 9
        static let background = Color(hex: 0x2B2523, opacity: 0.96)
        static let border = Color(hex: 0xFFFFFF, opacity: 0.18)
        static let shadow = Color(hex: 0x000000, opacity: 0.45)
        /// CSS blur 44.
        static let shadowRadius: CGFloat = 22
        static let shadowY: CGFloat = 10
        static let rowHeight: CGFloat = 44
        static let rowRadius: CGFloat = 21
        static let pressed = Color(hex: 0xFFFFFF, opacity: 0.14)
        static let fontSize: CGFloat = 17
        static let checkX: CGFloat = 11
        static let checkWidth: CGFloat = 14
        static let iconX: CGFloat = 34
        static let iconBox: CGFloat = 24
        static let phoneWidth: CGFloat = 12.5
        static let laptopWidth: CGFloat = 24
        static let outputWidth: CGFloat = 20
        static let textX: CGFloat = 66
        static let lineColour = Color(hex: 0xFFFFFF, opacity: 0.14)
        static let lineMarginY: CGFloat = 6
        static let lineMarginX: CGFloat = 12
        static let opensFrom: CGFloat = 0.6
        static let openResponse: Double = 0.3
        static let openDamping: Double = 0.82
        static let closeTime: Double = 0.16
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
