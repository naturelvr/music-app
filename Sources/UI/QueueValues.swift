import SwiftUI

/// Values for the queue: engine numbers, the queue inside the player (0.36.0) and the sleep timer.
enum QueueValues {
    enum Engine {
        /// Upcoming autoplay songs kept in the queue.
        static let autoplayTarget = 24
        /// Fetch the next radio page when fewer upcoming autoplay songs than this are left.
        static let autoplayRefillBelow = 12
        /// Fewer songs than this left in the radios: the first one's next page is fetched, too (0.50.0).
        static let autoplayPoolLow = 60
        /// Radios kept.
        static let autoplayPools = 6
        /// A list gets similar songs once fewer of its own songs than this are left (0.36.0).
        static let autoplayStartBelow = 5
        /// Songs after the current one whose stream links are resolved ahead (autoplay queues).
        /// The first of them is also loaded into the player.
        static let linksAhead = 3
        /// A resolved stream link older than this is resolved again before use.
        static let maxLinkAge: TimeInterval = 30 * 60
        /// Previous restarts the song after this many seconds of playing.
        static let previousRestartAfter: Double = 3
        /// The current position is saved this often while playing.
        static let positionSaveInterval: Double = 5
        /// Played-history entries kept (for Previous in shuffle mode).
        static let historyLimit = 500
    }

    // MARK: - Queue in the player (0.36.0, design/player-0.35/SPEC.md)

    /// Shuffle, Repeat, AutoPlay, Crossfade (0.38.0): each 77.7 wide. From the screen's top-left.
    enum Buttons {
        static let x: CGFloat = 25
        static let y: CGFloat = 175
        static let width: CGFloat = 352
        static let height: CGFloat = 38.8
        static let gap: CGFloat = 13.7
        static let fill = Color.white.opacity(0.10)
        static let shuffleWidth: CGFloat = 19.9
        static let repeatWidth: CGFloat = 19
        static let autoplayWidth: CGFloat = 22.1
        /// Our own drawing (`CrossfadeIcon`): stroke 2.05, the falling line at 45%.
        static let crossfadeWidth: CGFloat = 19.6
        static let crossfadeHeight: CGFloat = 14.6
        static let crossfadeStroke: CGFloat = 2.05
        static let crossfadeFalling: Double = 0.45
        static let changeFade: Double = 0.35
        static let pressedScale: CGFloat = 0.94
        static let pressDuration: Double = 0.25
    }

    /// The list: from under the buttons to the screen's bottom; what the player's buttons cover is
    /// masked away while they show.
    enum List {
        static let y: CGFloat = 227
        static let height: CGFloat = 874 - 227
        /// The list's visible end while the buttons show: 6 above the progress bar.
        static let shownHeight: CGFloat = 648 - 227
        static let fadeTop: CGFloat = 14
        static let fadeBottom: CGFloat = 40
        /// Room under the last row, clear of the fade.
        static let endGap: CGFloat = 40
        /// Scrolling down: the player's buttons move this far down and out; the list grows with them.
        static let controlsShift: CGFloat = 85
        static let hideDuration: Double = 0.18
        static let showDuration: Double = 0.3
        /// Rows shown at first, and added when scrolling near the end (Nikola: at most ~30 at once).
        static let window = 30
        static let loadMoreWithin = 8
    }

    /// "Queue" and "Clear": the list's first row, it scrolls away with the songs. Centre at y 247;
    /// the first cover's top at 276.
    enum Header {
        static let centreY: CGFloat = 20
        static let height: CGFloat = 276 - 227 - Rows.coverInCell
        static let textSize: CGFloat = 17
        static let clearOpacity: Double = 0.65
        static let clearOffOpacity: Double = 0.25
        static let clearHitWidth: CGFloat = 70
        static let clearHitHeight: CGFloat = 40
    }

    enum Rows {
        static let pitch: CGFloat = 57.6
        static let coverSize: CGFloat = 49
        static let coverRadius: CGFloat = 4
        static let coverX: CGFloat = 25
        /// The cover is centred in its cell.
        static let coverInCell: CGFloat = (57.6 - 49) / 2
        static let textX: CGFloat = 86
        static let textWidth: CGFloat = 247
        static let titleSize: CGFloat = 17
        static let titleLineHeight: CGFloat = 20
        static let artistSize: CGFloat = 14
        static let artistLineHeight: CGFloat = 19
        /// From the cover's top.
        static let titleDY: CGFloat = 6
        static let artistDY: CGFloat = 26
        /// Highlight colour at 60%.
        static let artistOpacity: Double = 0.6
        /// Three lines, 22 x 13, the right edge 31 from the screen's.
        static let handleX: CGFloat = 349
        static let handleDY: CGFloat = 18
        static let handleWidth: CGFloat = 22
        static let handleHeight: CGFloat = 13
        static let handleStroke: CGFloat = 1.4
        static let handleOpacity: Double = 0.4
        /// The pan that starts a drag: 54 pt around the handle.
        static let handleTouchMinX: CGFloat = 332
        static let handleTouchMaxX: CGFloat = 386
        /// Video badge: icon, gap, then "Video", "•" with 6 on each side.
        static let videoIconSize: CGFloat = 13
        static let videoIconGap: CGFloat = 5
        static let dotSpacing: CGFloat = 6
        /// The lifted row while dragging.
        static let liftFill: CGFloat = 0.09
        static let liftShadowOpacity: Float = 0.28
        static let liftShadowRadius: CGFloat = 9
    }

    // MARK: - Sleep timer (in the player's three dots menu, 0.36.0)

    enum SleepTimer {
        static let options: [SleepChoice] = [.minutes(5), .minutes(10), .minutes(15), .minutes(30), .minutes(45), .minutes(60), .endOfTrack]
        /// Fade-out before the pause when a timed timer runs out ("short fade-out is fine").
        static let fadeSeconds: Double = 3
        static let fadeSteps = 30
    }

    // MARK: - The pages' "..." button

    enum Menu {
        /// Glass circle 44 at the top right: right margin 16, top 62 (same as the back button).
        static let buttonX: CGFloat = 342
        static let buttonY: CGFloat = 62
        static let buttonSize: CGFloat = 44
        static let dotsWidth: CGFloat = 19.2
    }
}
