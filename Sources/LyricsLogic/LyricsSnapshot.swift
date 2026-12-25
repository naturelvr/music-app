/// What the rows show at a moment. Changes only when a line starts, ends or goes dark, so the rows are
/// rebuilt only then.
struct LyricsSnapshot: Equatable, Sendable {
    enum LineState: Equatable, Sendable {
        case upcoming
        case active
        /// Just sung (word sync): its letters are still settling. `isLit`: white until the next row begins (0.57.0).
        case settling(isLit: Bool)
        case done(isLit: Bool)

        /// White, or on its way to it.
        var isLit: Bool {
            switch self {
            case .upcoming: false
            case .active: true
            case let .settling(isLit), let .done(isLit): isLit
            }
        }

        /// Sung, and the next row has begun.
        var isDark: Bool { self != .upcoming && !isLit }
    }

    var anchor: Int?
    var lines: [LineState]
    /// Per row: dots that are showing.
    var dots: [Bool]
    /// Lines a jump went over: they change without a fade, or they would light up on the way (0.57.0).
    var passed: Set<Int> = []

    /// `litEnds`: from `LyricsTiming`. `lead`: the page is this far ahead of the colours. While paused a jump to a
    /// line can stop a little before it: the line above is dark then.
    static func make(_ lyrics: Lyrics, _ items: [LyricsTiming.Item], litEnds: [Double], time: Double, lead: Double,
                     isRunning: Bool) -> LyricsSnapshot {
        let lines: [LineState] = lyrics.lines.indices.map { index in
            switch LyricsTiming.state(lyrics, line: index, time: time) {
            case .upcoming:
                return .upcoming
            case .active:
                return .active
            case .done:
                let isLit = time + (isRunning ? 0 : LyricsTiming.pausedSlack) < litEnds[index]
                let isSettling = lyrics.sync == .word
                    && time < LyricsTiming.lineEnd(lyrics, index) + LyricsTiming.letterSettle + 0.1
                return isSettling ? .settling(isLit: isLit) : .done(isLit: isLit)
            }
        }
        let dots: [Bool] = items.map { item in
            guard case let .dots(start, end) = item else { return false }
            return LyricsTiming.dots(start: start, end: end, time: time).shown
        }
        return LyricsSnapshot(anchor: LyricsTiming.anchor(items, lyrics, time: time + lead), lines: lines, dots: dots)
    }

    /// This one, coming after `old`.
    func following(_ old: LyricsSnapshot, isJump: Bool) -> LyricsSnapshot {
        guard old.lines.count == lines.count, isJump || !old.passed.isEmpty else { return self }
        var next = self
        next.passed = old.passed.filter { lines[$0] == old.lines[$0] }
        if isJump {
            for index in lines.indices where lines[index] != old.lines[index] && !lines[index].isLit && !old.lines[index].isLit {
                next.passed.insert(index)
            }
        }
        return next
    }
}
