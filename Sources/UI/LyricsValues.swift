import CoreGraphics
import SwiftUI

/// Every value of the lyrics view (0.17.0), from `design/phase5/LyricsDemo.html`, approved by
/// Nikola on 20 Dec 2026. Positions from the screen's top-left (402 x 874), as in Now Playing.
/// Timing rules (gaps, blur steps, word fill and lift) are in `LyricsTiming`.
enum LyricsValues {
    /// Opening and closing (0.35.0), measured from Nikola's recording of Spotify (22 Dec).
    enum Motion {
        /// Name, artist, star and dots slide as one piece, both ways.
        static let slideResponse: Double = 0.32
        static let slideDamping: Double = 0.95
        /// Reduce Motion only (0.39.0, else `CoverMove`): the small cover fades in place; the big one blurs
        /// fast and clears slowly.
        static let thumbnailFade: Double = 0.3
        static let blurIn: Double = 0.12
        static let blurOut: Double = 0.3
        /// The lyrics come in after a short wait and leave first.
        static let linesDelay: Double = 0.13
        static let linesIn: Double = 0.2
        static let linesOut: Double = 0.13
        /// Player opened while lyrics were left open: how long the big cover shows first.
        static let reopenDelay: Double = 0.45
    }

    enum Cover {
        /// Of the soft blurred cover. Its blur is in `MovingCoverMaker`: 60 pt, strong enough that a bright
        /// spot doesn't glow behind the text.
        static let brightness: Double = 0.6
    }

    /// The blurred cover behind the whole screen (0.47.0, `49-2-full-screen.html`).
    enum Backdrop {
        /// Rows of the blurred copy: 80 for the 540 pt of the cover, the rest mirrored down to 874 pt.
        static let rows = 130
        static let shownRows: CGFloat = 80 * 874 / 540
        /// On average not brighter than this: on a white cover the text has a contrast of 6.4, the artist 3.1.
        static let brightest: Double = 95.0 / 255
        /// Full screen: a 3:4 cover 874 pt high is wider than the screen.
        static let fullWidth: CGFloat = 402 / (874 * 3 / 4)
    }

    /// One picture shrinks from the big cover into the header's square and back (0.39.0, approved in
    /// `queue-picture-demo.html`). The shares are of the way: 0 = big, 1 = square.
    enum CoverMove {
        static let openResponse: Double = 0.25
        static let closeResponse: Double = 0.4
        static let damping: Double = 0.95
        /// Round corners, solid lower edge and blurred background are complete from here on.
        static let roundAt: CGFloat = 0.625
        static let solidAt: CGFloat = 0.45
        static let blurredAt: CGFloat = 0.35
    }

    /// The moving cover (0.46.0, `46-6-queue.html`).
    enum MovingCover {
        static let framesPerSecond: Float = 30
        /// Lyrics or queue closed: the still cover comes back sharp, the moving one over it.
        static let returnFade: Double = 0.3
        /// Vivid is this much darker behind the queue, for its small artist lines.
        static let queueShade: Double = 0.35
        static let shadeFade: Double = 0.3
    }

    enum Thumbnail {
        static let x: CGFloat = 25
        static let y: CGFloat = 86.5
        static let size: CGFloat = 73
        static let cornerRadius: CGFloat = 8
    }

    /// Where the player's title block goes while lyrics are open.
    enum Header {
        static let x: CGFloat = 111
        static let titleY: CGFloat = 103
        /// 28 -> 17 pt, from the title's top left.
        static let titleScale: CGFloat = 0.607
        /// The artist's top, from the title's top.
        static let artistDY: CGFloat = 21
        /// Up to the star.
        static let artistWidth: CGFloat = 172
        /// Centre of the star and the dots.
        static let actionsY: CGFloat = 123
    }

    enum Lines {
        static let x: CGFloat = 25
        static let width: CGFloat = 352
        static let fontSize: CGFloat = 26
        static let fontWeight: Font.Weight = .bold
        static let lineHeight: CGFloat = 32
        /// Space below every line (and below the dots).
        static let gap: CGFloat = 29
        /// Top of the current line on screen.
        static let currentTop: CGFloat = 297
        /// Top of the first line before anything is sung (scroll offset 0).
        static let firstTop: CGFloat = 377
        static let dim = Color(hex: 0xF4F6F7, opacity: 0.35)
        static let sung = Color.white
        /// Plain text (no timing).
        static let plain = Color(hex: 0xF4F6F7, opacity: 0.85)
        /// Blur changes ease over 0.35 s (CSS transition).
        static let blurFade: Double = 0.35
        /// A sung line stays white and fades to 35 % over 0.3 s (v2, from the recording).
        static let doneOpacity: Double = 0.35
        static let doneFade: Double = 0.3
        /// Line timing: the next line fades to white (0.48.0, `48-2-line-change.html`).
        static let startFade: Double = 0.3
    }

    /// "Lyrics from …" below the last line (0.48.0). In the space every line has below it already.
    enum Credit {
        static let fontSize: CGFloat = 13
        static let fontWeight: Font.Weight = .medium
        static let height: CGFloat = 32
        static let colour = Color(hex: 0xF4F6F7, opacity: 0.45)
    }

    /// Background vocals (v2): small, 3 pt under their line (estimated from the recording).
    enum Background {
        static let fontSize: CGFloat = 16
        static let fontWeight: Font.Weight = .semibold
        static let lineHeight: CGFloat = 20
        static let gapAbove: CGFloat = 3
    }

    /// Letter wave (v2): as the fill reaches a letter it rises 3 pt, grows 8 % and glows
    /// (CSS `drop-shadow(0 0 6px rgba(255,255,255,.55))`), all times the lift (`LyricsTiming.letterLift`).
    enum Letter {
        static let lift: CGFloat = 3
        static let grow: CGFloat = 0.08
        static let glowOpacity: Double = 0.55
        /// CSS blur 6 px ≈ SwiftUI shadow radius 3 (CSS blur radius = 2σ).
        static let glowRadius: CGFloat = 3
    }

    enum Dots {
        static let size: CGFloat = 13.6
        static let spacing: CGFloat = 10.2
        static let dim: Double = 0.35
        /// Breathing while waiting: scale 1 to 1.12 and back every 1.6 s.
        static let breatheScale: CGFloat = 1.12
        static let breathePeriod: Double = 1.6
    }

    /// The lyrics scroll view starts at y 203 (0.35.0; 236 before): above it a drag closes Now Playing. Its
    /// rows still draw above that edge (no clipping), where the mask fades them out.
    enum Scroll {
        static let top: CGFloat = 203
        /// After a tap on a word, the tapped row stays held this long while the player seeks.
        static let tapHold: Double = 1.5
        /// A jump further than this (about five lines) fades to the new place (0.57.0).
        static let farJump: CGFloat = 320
    }

    enum Mask {
        /// Lines fade out above the header: clear until 163, opaque from 203.
        static let topClear: CGFloat = 163
        static let topOpaque: CGFloat = 203
        /// Bottom edge: above the progress bar (648 as the queue, 0.39.0; 600 before), or near the bottom
        /// while the controls are hidden (830).
        static let bottomShown: CGFloat = 648
        static let bottomHidden: CGFloat = 830
        static let bottomFade: CGFloat = 40
        /// Below this line touches belong to the controls while they show (0.39.0): the top of the progress
        /// bar's touch area.
        static let touchBottom: CGFloat = 636
    }

    enum Timing {
        /// A line change moves this many rows above and below the playing one (its times are in `LyricsGlide`).
        static let glideRowsAbove = 6
        static let glideRowsBelow = 14
        /// The song's time went this far at once: a jump (0.57.0).
        static let jumpAhead: Double = 1.5
        static let jumpBack: Double = 0.3
        static let jumpOut: Double = 0.08
        static let jumpIn: Double = 0.14
        /// Auto-scroll comes back 3 s after scrolling by hand (`LyricsReturn`); the blur comes back at the
        /// end of that way (0.46.0).
        static let manualResume: Double = 3
        static let returnBlurDelay: Double = 0.3
        static let returnBlurFade: Double = 0.5
        /// Controls hide after 4 s without a touch while playing (synced lyrics only); a tap on the
        /// lyrics outside the words shows / hides them.
        static let controlsHide: Double = 4
        static let controlsFade: Double = 0.3
    }

    enum Empty {
        static let y: CGFloat = 297
        static let fontSize: CGFloat = 20
        static let fontWeight: Font.Weight = .semibold
        static let colour = Color(hex: 0xF4F6F7, opacity: 0.7)
    }
}

private extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}
