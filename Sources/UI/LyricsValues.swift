import CoreGraphics
import SwiftUI

/// Every value of the lyrics view (0.17.0), from `design/phase5/LyricsDemo.html`, approved by
/// Nikola on 20 Dec 2026. Positions from the screen's top-left (402 x 874), as in Now Playing.
/// Timing rules (gaps, blur steps, word fill and lift) are in `LyricsTiming`.
enum LyricsValues {
    /// Open and close: cover blur, header, like button, lyrics fade (CSS `.45s ease`).
    static let openDuration: Double = 0.45

    enum Cover {
        /// CSS `blur(18px) brightness(.55)`.
        static let blur: CGFloat = 18
        static let brightness: Double = 0.55
    }

    enum Thumbnail {
        static let x: CGFloat = 24
        static let y: CGFloat = 119
        static let size: CGFloat = 70
        static let cornerRadius: CGFloat = 6
        /// Grows from 0.9 (top-left anchor) while it fades in.
        static let closedScale: CGFloat = 0.9
    }

    enum Header {
        static let x: CGFloat = 113
        static let titleY: CGFloat = 124
        static let width: CGFloat = 209
        /// Title line 34 + 2 below it (the demo's layout).
        static let artistY: CGFloat = 160
    }

    enum Like {
        /// The like button's top while lyrics are open (closed: 584).
        static let openY: CGFloat = 132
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
        static let currentTop: CGFloat = 330
        /// Top of the first line before anything is sung (scroll offset 0).
        static let firstTop: CGFloat = 410
        static let dim = Color(hex: 0xF4F6F7, opacity: 0.35)
        static let sung = Color.white
        /// Plain text (no timing).
        static let plain = Color(hex: 0xF4F6F7, opacity: 0.85)
        /// Blur changes ease over 0.35 s (CSS transition).
        static let blurFade: Double = 0.35
        /// A sung line stays white and fades to 35 % over 0.3 s (v2, from the recording).
        static let doneOpacity: Double = 0.35
        static let doneFade: Double = 0.3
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

    /// The lyrics scroll view starts at y 236 (0.17.2): above it a drag closes Now Playing. Its
    /// rows still draw above that edge (no clipping), where the mask fades them out.
    enum Scroll {
        static let top: CGFloat = 236
        /// After a tap on a word, the tapped row stays held this long while the player seeks.
        static let tapHold: Double = 1.5
    }

    enum Mask {
        /// Lines fade out above the header: clear until 196, opaque from 236.
        static let topClear: CGFloat = 196
        static let topOpaque: CGFloat = 236
        /// Bottom edge: above the controls (600), or near the bottom while they are hidden (830).
        static let bottomShown: CGFloat = 600
        static let bottomHidden: CGFloat = 830
        static let bottomFade: CGFloat = 40
    }

    enum Timing {
        /// Line change (v2): every row glides 0.5 s, cubic-bezier(.2,.8,.2,1); each row further
        /// down starts 0.045 s later, at most 6 steps.
        static let glideDuration: Double = 0.5
        static let staggerDelay: Double = 0.045
        static let staggerRows = 6
        /// Auto-scroll comes back 3 s after scrolling by hand.
        static let manualResume: Double = 3
        /// Controls hide after 4 s without a touch while playing (synced lyrics only); a tap on the
        /// lyrics outside the words shows / hides them.
        static let controlsHide: Double = 4
        static let controlsFade: Double = 0.3
    }

    enum Empty {
        static let y: CGFloat = 330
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
