import SwiftUI

/// Values for the queue (Build A: engine numbers and the Now Playing shuffle/repeat states;
/// Build B, 0.14.0: the Queue sheet, edit mode and sleep timer from the boards in `design/`
/// (Queue, QueueShuffleRepeat, QueueEdit, QueueEditSelected, SleepTimer, SleepTimerActive).
/// Positions are relative to the panel's top-left unless noted.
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

    // MARK: - Queue sheet (Build B)

    /// The panel. Nikola (16 Dec): Liquid Glass over Now Playing's background, so its colour comes
    /// from the song; the board's olive gradient is a stand-in and is not used.
    enum Sheet {
        static let x: CGFloat = 8
        static let y: CGFloat = 340.6
        static let width: CGFloat = 386
        static let height: CGFloat = 525.4
        static let radius: CGFloat = 40
        /// 0.14.1 (Nikola, from his Spotify screenshots): clear Liquid Glass, plain white fill 8%,
        /// black dim 0% (was regular glass + white 10%: twice as milky as Spotify). Live-tunable on
        /// the debug screen ("Queue glass"); these are the defaults.
        /// 0.14.2: back to regular (frosted) glass, white fill 4% (b36: clear, 8%; clear glass showed
        /// Now Playing sharp through the sheet).
        static let glassClearDefault = false
        static let fillPercentDefault = 4
        static let dimPercentDefault = 0
        /// Black scrim over Now Playing while the sheet is open (Spotify: about 67%). 0.14.2.
        static let scrimPercentDefault = 65
        static let scrimPercentRange = 0...90
        static let scrimPercentStep = 5
        static let scrimFade: Double = 0.25
        static let fillPercentRange = 0...25
        static let fillPercentStep = 2
        static let dimPercentRange = 0...40
        static let dimPercentStep = 5
        /// UserDefaults keys of the debug controls.
        /// New keys in 0.14.2 ("v2"), so values stored on the phone by b36's controls don't hide the new defaults.
        static let glassClearKey = "queueGlass.v2.clear"
        static let fillPercentKey = "queueGlass.v2.fillPercent"
        static let dimPercentKey = "queueGlass.v2.dimPercent"
        static let scrimPercentKey = "queueGlass.v2.scrimPercent"
        /// Edge highlight kept (Nikola): 1 pt border, white 7% (the panel's board border).
        static let borderWidth: CGFloat = 1
        static let border = Color.white.opacity(0.07)
        /// Drag down this far (or flick) to close.
        static let closeDistance: CGFloat = 120
        static let closeFlick: CGFloat = 400
    }

    enum Handle {
        static let x: CGFloat = 175
        static let y: CGFloat = 11.4
        static let width: CGFloat = 34
        static let height: CGFloat = 4
        static let colour = Color.white.opacity(0.35)
    }

    enum Header {
        static let titleX: CGFloat = 15.4
        static let titleY: CGFloat = 20
        /// 0.14.1 text sizes (Nikola, measured against Spotify): current sizes x factor. Fixed
        /// sizes (`.system(size:)`), so Dynamic Type cannot change them. Line-height frames and tops
        /// are unchanged; `QueueText.capShift` keeps each text's cap top where it was.
        static let titleSizeOld: CGFloat = 24
        static let titleSize: CGFloat = 24 * 0.83 * 0.95 // 18.924 (0.14.2: x0.95 of b36's 19.92)
        static let titleLineHeight: CGFloat = 30
        static let titleTracking: CGFloat = -0.2
        /// "(N)" after "Edit Queue": 20 semibold, accent.
        static let countSize: CGFloat = 20 * 0.83 * 0.95 // 15.77, same factors as the title
        static let playingY: CGFloat = 47.5
        static let playingSizeOld: CGFloat = 15
        static let playingSize: CGFloat = 15 * 0.85 * 0.95 // 12.1125 (0.14.2: x0.95 of b36's 12.75)
        static let playingLineHeight: CGFloat = 19
        /// "Playing" at 60%, the context name at 100%.
        static let playingDim: Double = 0.6
        /// Edit pill (only while repeat is all or one).
        static let editX: CGFloat = 308.8
        static let editY: CGFloat = 23.4
        static let editWidth: CGFloat = 61.5
        static let editHeight: CGFloat = 30
        static let editSize: CGFloat = 16
        static let editFill = Color.white.opacity(0.14)
        /// Edit mode X: 18 x 18 at (346, 29), stroke 2, 44 pt touch area.
        static let closeX: CGFloat = 346
        static let closeY: CGFloat = 29
        static let closeSize: CGFloat = 18
        static let closeStroke: CGFloat = 2
    }

    /// The playing song's row (not in the scrolling list).
    enum NowRow {
        static let coverX: CGFloat = 15.4
        static let coverY: CGFloat = 80.4
        static let coverYEdit: CGFloat = 69.4
        /// Title and subtitle tops relative to the cover top (82.9 - 80.4, 107.4 - 80.4).
        static let titleDY: CGFloat = 2.5
        static let subtitleDY: CGFloat = 27
        static let textX: CGFloat = 73
        /// Text right edge: right 62.
        static let textRight: CGFloat = 62
        static let buttonX: CGFloat = 341.8
        /// Button top relative to the cover top (88.15 - 80.4).
        static let buttonDY: CGFloat = 7.75
        static let buttonSize: CGFloat = 30.5
        static let buttonFill = Color(red: 0xf4 / 255, green: 0xf6 / 255, blue: 0xf7 / 255)
        static let buttonInk = Color(red: 0x12 / 255, green: 0x14 / 255, blue: 0x16 / 255)
        static let buttonIconSize: CGFloat = 14
    }

    enum Rows {
        static let coverSize: CGFloat = 46
        static let coverRadius: CGFloat = 4
        static let pitch: CGFloat = 61.5
        /// A cell is one pitch tall with the cover centred: (61.5 - 46) / 2.
        static let coverInCell: CGFloat = 7.75
        static let coverX: CGFloat = 15.4
        static let coverXEdit: CGFloat = 50
        static let textX: CGFloat = 73
        static let textXEdit: CGFloat = 107.8
        static let textRight: CGFloat = 62
        static let textRightEdit: CGFloat = 40
        static let titleSizeOld: CGFloat = 16
        static let titleSize: CGFloat = 16 * 0.95 // 15.2
        static let titleLineHeight: CGFloat = 20
        static let subtitleSizeOld: CGFloat = 14
        static let subtitleSize: CGFloat = 14 * 0.92 // 12.88
        static let subtitleLineHeight: CGFloat = 18
        /// E badge 11.2 x 11.2 (was 13, SearchValues.ExplicitBadge); letter and corner scale with it.
        static let badgeScale: CGFloat = 11.2 / 13
        static let badgeSize: CGFloat = 11.2
        static let badgeLetterSize: CGFloat = 9.5 * 11.2 / 13 // 8.18
        static let badgeRadius: CGFloat = 3 * 11.2 / 13 // 2.58
        /// Title and subtitle tops relative to the cover top (2.5, 27.0).
        static let titleDY: CGFloat = 2.5
        static let subtitleDY: CGFloat = 27
        static let subtitleOpacity: Double = 0.7
        /// Drag handle: three lines 14 wide at y 2, 7, 12, stroke 1.5, at x 356, 16 below the cover top.
        static let handleX: CGFloat = 356
        static let handleDY: CGFloat = 16
        static let handleSize: CGFloat = 14
        static let handleStroke: CGFloat = 1.5
        /// The pan that starts a drag: 44 pt around the handle (handle centre x 363).
        static let handleTouchMinX: CGFloat = 341
        static let handleTouchMaxX: CGFloat = 385
        /// Video badge: 14 pt icon, 5 gap, then "Video", "•" with 6 on each side.
        static let videoIconSize: CGFloat = 14 * 11.2 / 13 // 12.06, scaled like the E badge
        static let videoIconGap: CGFloat = 5
        static let dotSpacing: CGFloat = 6
        /// Edit mode selection: ring 15.4 at x 19 (stroke 1.6, white 45%), selected 21 at x 16 with a 13 pt check.
        static let ringX: CGFloat = 19
        static let ringSize: CGFloat = 15.4
        static let ringStroke: CGFloat = 1.6
        static let ringColour = Color.white.opacity(0.45)
        static let selectedX: CGFloat = 16
        static let selectedSize: CGFloat = 21
        static let checkSize: CGFloat = 13
        static let checkStroke: CGFloat = 3.2
        /// The lifted row while dragging.
        static let liftScale: CGFloat = 1.03
        static let liftShadowOpacity: Float = 0.45
        static let liftShadowRadius: CGFloat = 12
    }

    /// The scrolling list (between the playing row and the bottom buttons).
    /// 0.14.1: the playing row, divider and label are a pinned header; only rows scroll, under it.
    enum List {
        /// Scroll area top: 175 with a label, 130 without; bottom 8 above the buttons (436.4).
        static let scrollTopLabel: CGFloat = 175
        static let scrollTopNoLabel: CGFloat = 130
        static let scrollBottom: CGFloat = 436.4 - 8 // 428.4
        /// 12 from the scroll top to the first cover (187.0 / 142.0): the cell has 7.75 above its
        /// cover, so the content inset to the first cell is 12 - 7.75.
        static let toFirstCover: CGFloat = 12
        static let insetBottom: CGFloat = 12
        /// Both edges: rows fade out (alpha only) over 12 pt. 0.14.2: no blur/material bands (they drew
        /// visible lines at 175 and 428).
        static let edgeFade: CGFloat = 12
        /// Pinned label: divider at 142.4, label top at 154.
        static let dividerY: CGFloat = 142.4
        static let labelY: CGFloat = 154
        static let labelFade: Double = 0.2
        /// Edit mode keeps its board geometry and rule: rows from 130.5 (first cell top 122.75) to 458, no fade.
        static let topEdit: CGFloat = 122.75
        static let bottomEdit: CGFloat = 458
        static let labelSizeOld: CGFloat = 15
        static let labelSize: CGFloat = 15 * 0.83 * 0.97 // 12.0765 (0.14.2: x0.97 of b36's 12.45)
        static let labelLineHeight: CGFloat = 19
        static let labelOpacity: Double = 0.6
        static let divider = Color.white.opacity(0.10)
        /// Rows shown at first, and added when scrolling near the end (Nikola: at most ~30 at once).
        static let window = 30
        static let loadMoreWithin = 8
    }

    /// Shuffle / Repeat / Timer.
    enum Buttons {
        static let xs: [CGFloat] = [24.3, 139.4, 254.5]
        static let y: CGFloat = 436.4
        static let width: CGFloat = 107
        static let height: CGFloat = 56.4
        static let radius: CGFloat = 7 // was 14
        /// 0.14.1: plain white 10%, no glass, no border (glass on glass made square patches).
        static let fill = Color.white.opacity(0.10)
        /// 0.14.2 (Spotify reference): each icon centred in a fixed 24 pt box whose top is 8 below the
        /// button top (shuffle 20.66 -> top 9.67, timer 24 -> 8, repeat 25.43 -> 7.29); the label's cap
        /// top at a fixed 39.5, independent of the icon. (b36 had the content ~15 pt too low.)
        static let iconBoxY: CGFloat = 8
        static let iconBoxHeight: CGFloat = 24
        static let labelCapTop: CGFloat = 39.5
        static let labelSize: CGFloat = 14 * 0.78 * 0.93 // 10.1556 (0.14.2: x0.93 of b36's 10.92)
        static let labelLineHeight: CGFloat = 16
        static let shuffleIconWidth: CGFloat = 23.29
        static let shuffleIconHeight: CGFloat = 20.66
        static let repeatIconSize: CGFloat = 25.43
        static let timerIconSize: CGFloat = 24
        /// Timer (stopwatch) drawn from the board's SVG in a 24 grid: circle (12, 13.5) r 8, hand
        /// (12, 13.5)-(12, 9.5), crown (9.5, 2.5)-(14.5, 2.5) and (12, 2.5)-(12, 5.5), stroke 2.
        static let timerStroke: CGFloat = 2
    }

    /// Edit mode pills.
    enum EditBar {
        static let y: CGFloat = 449.4
        static let height: CGFloat = 30.5
        static let moveUpWidth: CGFloat = 80
        static let removeWidth: CGFloat = 78
        static let textSize: CGFloat = 15
        /// Nothing selected: Move up at 15.4, Remove at 105, fill 7%, text 35%.
        static let moveUpX: CGFloat = 15.4
        static let removeX: CGFloat = 105
        static let dimFill = Color.white.opacity(0.07)
        static let dimText = Color.white.opacity(0.35)
        /// With a selection: round X 30.5 at 15.4 (14 pt cross, stroke 2.2), Move up at 55.8, Remove at 145.5, fill 14%.
        static let clearX: CGFloat = 15.4
        static let clearIcon: CGFloat = 14
        static let clearStroke: CGFloat = 2.2
        static let moveUpXSelected: CGFloat = 55.8
        static let removeXSelected: CGFloat = 145.5
        static let activeFill = Color.white.opacity(0.14)
    }

    // MARK: - Sleep timer (SleepTimer, SleepTimerActive)

    enum SleepTimer {
        static let options: [SleepChoice] = [.minutes(5), .minutes(10), .minutes(15), .minutes(30), .minutes(45), .minutes(60), .endOfTrack]
        /// Board values (Nikola: kept, not glass).
        static let fill = Color(red: 0x1f / 255, green: 0x1f / 255, blue: 0x1f / 255)
        static let dim = Color.black.opacity(0.72)
        static let x: CGFloat = 8
        static let width: CGFloat = 386
        static let radius: CGFloat = 38
        /// Off: top 363, height 503; running: top 311.4, height 554.6 (bottom 866 in both).
        static let y: CGFloat = 363
        static let yActive: CGFloat = 311.4
        static let bottom: CGFloat = 866
        static let handleY: CGFloat = 11.5
        static let titleY: CGFloat = 27
        static let titleSize: CGFloat = 20
        static let titleLineHeight: CGFloat = 30
        static let dividerY: CGFloat = 68.6
        static let divider = Color.white.opacity(0.12)
        static let optionX: CGFloat = 15.7
        static let firstOptionY: CGFloat = 96.7
        static let pitch: CGFloat = 51.9
        static let optionSize: CGFloat = 20
        static let optionLineHeight: CGFloat = 28
        /// Check: 20 x 20 at x 351, 4 below the option's top, stroke 2.4 (polyline 3 13 9 19 21 6 in 24).
        static let checkX: CGFloat = 351
        static let checkDY: CGFloat = 4
        static let checkSize: CGFloat = 20
        static let checkStroke: CGFloat = 2.4
        /// Fade-out before the pause when a timed timer runs out ("short fade-out is fine").
        static let fadeSeconds: Double = 3
        static let fadeSteps = 30
    }

    // MARK: - Liked songs "..." menu (PlaylistMenu board)

    enum Menu {
        /// Glass circle 44 at the top right: right margin 16, top 62 (same as the back button).
        static let buttonX: CGFloat = 342
        static let buttonY: CGFloat = 62
        static let buttonSize: CGFloat = 44
        static let iconSize: CGFloat = 22
        /// Popover at the board's place (beside the button; Nikola approved).
        static let x: CGFloat = 76
        static let y: CGFloat = 62
        static let width: CGFloat = 250
        static let radius: CGFloat = 32
        static let padding: CGFloat = 12
        static let rowHeight: CGFloat = 46
        /// The two-line item ("Exclude playlist from your taste profile") is 64 high in the board.
        static let tallRowHeight: CGFloat = 64
        static let rowPaddingH: CGFloat = 28
        static let textSize: CGFloat = 18
        static let lineHeight: CGFloat = 22
        static let border = Color.white.opacity(0.18)
        static let shadowOpacity: Double = 0.45
        static let shadowRadius: CGFloat = 25
        static let shadowY: CGFloat = 20
    }
}
