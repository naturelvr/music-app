import Foundation

/// What the lyrics view shows at a moment, from `design/phase5/LyricsDemo.html` (approved by
/// Nikola, 20 Dec 2026). Pure functions of the lyrics and the playback time.
enum LyricsTiming {
    /// A gap of this many seconds or more before a line shows the three dots.
    static let gapMinimum = 5.0
    /// The last line of LRC, with nothing after it, lasts this long.
    static let lastLineLength = 4.0
    /// Line-synced lines with no end: at most this long after their start (demo: 3.8 s).
    static let lineHold = 3.8
    /// The dots stop this long before the next line starts.
    static let dotsLead = 0.3
    /// Word fill: the soft edge runs from -12 % to 112 % (an 18 % edge on each side).
    static let fillFrom = -12.0
    static let fillTo = 112.0
    /// Word lift: rises over 0.25 s from the word's start, settles over 0.4 s after it ends.
    static let liftRise = 0.25
    static let liftSettle = 0.4
    /// Blur (pt) of lines that aren't current: past lines, and the line after dots.
    static let pastBlur = 2.5
    static let afterDotsBlur = 0.6
    /// Upcoming line d (1 = next): min(4, 0.6 + 1.1 (d - 1)).
    static let upcomingBlurBase = 0.6
    static let upcomingBlurStep = 1.1
    static let upcomingBlurMax = 4.0

    /// One row of the view: a line, or the three dots of a gap.
    enum Item: Equatable, Sendable {
        /// `line` is the index into `Lyrics.lines`.
        case line(Int)
        case dots(start: Double, end: Double)
    }

    /// Lines in order, with dots before every line that follows a gap of `gapMinimum` or more
    /// (also before the first line when it starts that late). Plain lyrics get no dots.
    static func items(_ lyrics: Lyrics) -> [Item] {
        var out: [Item] = []
        var previousEnd = 0.0
        for (index, line) in lyrics.lines.enumerated() {
            if lyrics.sync != .plain, line.start - previousEnd >= gapMinimum {
                out.append(.dots(start: previousEnd, end: line.start - dotsLead))
            }
            out.append(.line(index))
            previousEnd = lyrics.sync == .plain ? 0 : lineEnd(lyrics, index)
        }
        return out
    }

    /// When a line stops being sung: the word file's end; for line sync at most `lineHold`
    /// after its start, and never after the next line starts.
    static func lineEnd(_ lyrics: Lyrics, _ index: Int) -> Double {
        let line = lyrics.lines[index]
        let next = index + 1 < lyrics.lines.count ? lyrics.lines[index + 1].start : nil
        var end = line.end
        if lyrics.sync == .line { end = min(end, line.start + lineHold) }
        if let next { end = min(end, next) }
        return max(end, line.start)
    }

    static func start(_ item: Item, _ lyrics: Lyrics) -> Double {
        switch item {
        case let .line(index): lyrics.lines[index].start
        case let .dots(start, _): start
        }
    }

    /// The last item that has started at `time`; nil before the first one (and for plain text).
    static func current(_ items: [Item], _ lyrics: Lyrics, time: Double) -> Int? {
        guard lyrics.sync != .plain else { return nil }
        var found: Int?
        for (index, item) in items.enumerated() {
            if time >= start(item, lyrics) { found = index } else { break }
        }
        return found
    }

    /// True while the current line is being sung (white for line sync).
    static func isActive(_ items: [Item], _ lyrics: Lyrics, index: Int, current: Int?, time: Double) -> Bool {
        guard index == current, case let .line(line) = items[index] else { return false }
        return time < lineEnd(lyrics, line) + 0.01
    }

    /// Blur in pt for the item at `index`; 0 while scrolling by hand and for the active line.
    static func blur(items: [Item], lyrics: Lyrics, index: Int, current: Int?, time: Double, manual: Bool) -> Double {
        guard !manual, lyrics.sync != .plain else { return 0 }
        if isActive(items, lyrics, index: index, current: current, time: time) { return 0 }
        let c = current ?? -1
        let d = index - c
        if d < 0 { return pastBlur }
        if d == 0 { return upcomingBlurBase }
        if d == 1, c >= 0, case .dots = items[c] { return afterDotsBlur }
        return min(upcomingBlurMax, upcomingBlurBase + upcomingBlurStep * Double(d - 1))
    }

    /// Dots: how far each of the three has filled (0...1) and whether they show at all.
    static func dots(start: Double, end: Double, time: Double) -> (shown: Bool, fill: [Double]) {
        let shown = time >= start && time < end
        let p = end > start ? min(1, max(0, (time - start) / (end - start))) : 1
        return (shown, (0..<3).map { k in min(1, max(0, p * 3 - Double(k))) })
    }

    /// The pieces a line is drawn with: the Lyricsfile's pieces (syllables or words), or its
    /// text split at spaces. Each group is one word on screen (it never wraps inside).
    static func pieces(_ line: LyricLine) -> (texts: [String], groups: [[Int]]) {
        if !line.words.isEmpty {
            var groups: [[Int]] = [[]]
            for (index, word) in line.words.enumerated() {
                groups[groups.count - 1].append(index)
                if word.spaceAfter, index + 1 < line.words.count { groups.append([]) }
            }
            return (line.words.map(\.text), groups)
        }
        let texts = line.text.split(separator: " ").map(String.init)
        return (texts, texts.indices.map { [$0] })
    }

    /// Start and end of word `k` of a line. Real word times when the line has them (a word ends
    /// where the next begins; the last one at the line's end); otherwise the line split evenly.
    static func wordSpan(_ lyrics: Lyrics, line index: Int, word k: Int, count: Int) -> (start: Double, end: Double) {
        let line = lyrics.lines[index]
        let end = lineEnd(lyrics, index)
        if line.words.count == count, count > 0 {
            let start = line.words[k].start
            let next = k + 1 < count ? line.words[k + 1].start : end
            return (start, max(next, start))
        }
        let length = end - line.start
        let n = Double(max(count, 1))
        return (line.start + length * Double(k) / n, line.start + length * Double(k + 1) / n)
    }

    /// Word fill position (`fillFrom`...`fillTo`, percent of the word's width): before the word
    /// -12, sung 112; only on the current line (other lines are dim, -12).
    static func fill(span: (start: Double, end: Double), onCurrentLine: Bool, time: Double, manual: Bool) -> Double {
        guard onCurrentLine, !manual else { return fillFrom }
        let length = span.end - span.start
        let p = length > 0 ? min(1, max(0, (time - span.start) / length)) : (time >= span.start ? 1 : 0)
        return fillFrom + (fillTo - fillFrom) * p
    }

    /// Word lift 0...1 (smoothstep): rises over `liftRise` while sung, settles over `liftSettle`
    /// after; 0 off the current line. The view moves the word up 2 pt × lift with a glow.
    static func lift(span: (start: Double, end: Double), onCurrentLine: Bool, time: Double, manual: Bool) -> Double {
        guard onCurrentLine, !manual, time >= span.start else { return 0 }
        var x: Double
        if time < span.end { x = min(1, (time - span.start) / liftRise) } else { x = max(0, 1 - (time - span.end) / liftSettle) }
        x = min(1, max(0, x))
        return x * x * (3 - 2 * x)
    }
}
