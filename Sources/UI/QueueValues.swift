import SwiftUI

/// Values for the queue (Build A: engine numbers and the Now Playing shuffle/repeat states).
/// Build B adds the Queue sheet and sleep timer values from the boards here.
enum QueueValues {
    /// Accent for "on" states (shuffle, repeat), Nikola's #7fa8e0.
    static let accent = Color(red: 0x7f / 255, green: 0xa8 / 255, blue: 0xe0 / 255)

    /// The small "1" inside the repeat icon for Repeat One, in the icon's 24 x 24 grid
    /// (the icon is drawn at `NowPlayingValues.Transport.repeatIconSize`).
    /// Stem from (12.2, 7.8) down to (12.2, 14.5), flag from (10.0, 9.5) up to the stem top,
    /// same stroke width and round caps as the SVG.
    enum RepeatOne {
        static let grid: CGFloat = 24
        static let stemX: CGFloat = 12.2
        static let stemTop: CGFloat = 7.8
        static let stemBottom: CGFloat = 14.5
        static let flagX: CGFloat = 10.0
        static let flagY: CGFloat = 9.5
        static let line: CGFloat = 2.48 // in the grid, same as repeat.svg
    }

    enum Engine {
        /// Upcoming autoplay songs kept in the queue.
        static let autoplayTarget = 24
        /// Fetch the next radio page when fewer upcoming autoplay songs than this are left.
        static let autoplayRefillBelow = 12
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
}
