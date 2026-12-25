import Foundation

/// What the lyrics view shows at a moment, from `design/phase5/LyricsDemo.html` (v2, approved by
/// Nikola on 20 Dec 2026 from his Spotify / Spicy Lyrics recording). Pure functions of the lyrics
/// and the playback time.
enum LyricsTiming {
    /// A gap of this many seconds or more before a line shows the three dots.
    static let gapMinimum = 5.0
    /// The last line of LRC, with nothing after it, lasts this long.
    static let lastLineLength = 4.0
    /// Line-synced lines with no end: at most this long after their start.
    static let lineHold = 3.8
    /// The dots stop this long before the next line starts.
    static let dotsLead = 0.3
    /// The page sets off this long before the next line is sung (0.57.0).
    static let lead = 0.4
    /// See `LyricsSnapshot.make`.
    static let pausedSlack = 0.3
    /// Fill: the white front has a soft edge 18 % of the word wide; before the word it sits a whole
    /// edge to the left (nothing lit), when the word is sung it is at the word's right end.
    static let fillEdge = 0.18
    /// Letter wave: each letter rises as the fill reaches its middle (0.12 s in), then settles (0.45 s).
    static let letterRise = 0.12
    static let letterSettle = 0.45
    /// Blur (pt) by distance from the held line. Upcoming d (1 = next): min(4, 0.6 + 1.1 (d - 1));
    /// past d (1 = just above): min(4, 1.2 + 1.1 (d - 1)); the line right after the dots 0.6.
    static let afterDotsBlur = 0.6
    static let upcomingBlurBase = 0.6
    static let pastBlurBase = 1.2
    static let blurStep = 1.1
    static let blurMax = 4.0

    /// A main line and the background-vocal lines under it (indices into `Lyrics.lines`).
    struct Group: Equatable, Sendable {
        let main: Int
        let background: [Int]
        var lines: [Int] { [main] + background }
    }

    /// One row of the view: a group, or the three dots of a gap.
    enum Item: Equatable, Sendable {
        case group(Group)
        case dots(start: Double, end: Double)
    }

    enum LineState: Equatable, Sendable {
        case upcoming
        case active
        /// Sung: white, fading to dim (the view's opacity).
        case done
    }

    /// Main lines with their background lines (those that follow them). A background line with
    /// no main line before it is shown as a main line.
    static func groups(_ lyrics: Lyrics) -> [Group] {
        var out: [(main: Int, background: [Int])] = []
        for (index, line) in lyrics.lines.enumerated() {
            if line.isBackground, lyrics.sync != .plain, !out.isEmpty {
                out[out.count - 1].background.append(index)
            } else {
                out.append((index, []))
            }
        }
        return out.map { Group(main: $0.main, background: $0.background) }
    }

    /// Groups in order, with dots before every group that follows a gap of `gapMinimum` or more
    /// (also before the first one when it starts that late). Plain lyrics get no dots.
    static func items(_ lyrics: Lyrics) -> [Item] {
        var out: [Item] = []
        var previousEnd = 0.0
        for group in groups(lyrics) {
            let start = groupStart(lyrics, group)
            if lyrics.sync != .plain, start - previousEnd >= gapMinimum {
                out.append(.dots(start: previousEnd, end: start - dotsLead))
            }
            out.append(.group(group))
            previousEnd = lyrics.sync == .plain ? 0 : groupEnd(lyrics, group)
        }
        return out
    }

    /// When a line stops being sung. Main lines: never after the next main line starts. Line sync:
    /// at most `lineHold` after the start. Background lines keep their own end (they may overlap
    /// the next line).
    static func lineEnd(_ lyrics: Lyrics, _ index: Int) -> Double {
        let line = lyrics.lines[index]
        var end = line.end
        if !line.isBackground || lyrics.sync == .plain,
           let next = lyrics.lines[(index + 1)...].first(where: { !$0.isBackground }) {
            end = min(end, next.start)
        }
        if lyrics.sync == .line { end = min(end, line.start + lineHold) }
        return max(end, line.start)
    }

    /// A background part at the start of a line ("(Ooh) …") starts before its main line.
    static func groupStart(_ lyrics: Lyrics, _ group: Group) -> Double {
        group.lines.map { lyrics.lines[$0].start }.min() ?? 0
    }

    static func groupEnd(_ lyrics: Lyrics, _ group: Group) -> Double {
        group.lines.map { lineEnd(lyrics, $0) }.max() ?? 0
    }

    /// Until when each line stays white (0.57.0): the next row's start; the last row's until its own end.
    static func litEnds(_ items: [Item], _ lyrics: Lyrics) -> [Double] {
        var ends = lyrics.lines.indices.map { lineEnd(lyrics, $0) }
        for (index, item) in items.enumerated() where index + 1 < items.count {
            guard case let .group(group) = item else { continue }
            let next = start(items[index + 1], lyrics)
            for line in group.lines { ends[line] = max(ends[line], next) }
        }
        return ends
    }

    static func start(_ item: Item, _ lyrics: Lyrics) -> Double {
        switch item {
        case let .group(group): groupStart(lyrics, group)
        case let .dots(start, _): start
        }
    }

    static func end(_ item: Item, _ lyrics: Lyrics) -> Double {
        switch item {
        case let .group(group): groupEnd(lyrics, group)
        case let .dots(_, end): end
        }
    }

    /// The row the screen holds at y 297: the earliest one still being sung (so a line whose
    /// background vocals run on stays until they end), else the last one started; nil before the
    /// first (and for plain text).
    static func anchor(_ items: [Item], _ lyrics: Lyrics, time: Double) -> Int? {
        guard lyrics.sync != .plain else { return nil }
        var last: Int?
        for (index, item) in items.enumerated() {
            guard time >= start(item, lyrics) else { break }
            if time < end(item, lyrics) { return index }
            last = index
        }
        return last
    }

    static func state(_ lyrics: Lyrics, line index: Int, time: Double) -> LineState {
        let line = lyrics.lines[index]
        if time < line.start { return .upcoming }
        return time < lineEnd(lyrics, index) ? .active : .done
    }

    static func isActive(_ lyrics: Lyrics, _ item: Item, time: Double) -> Bool {
        guard case let .group(group) = item else { return false }
        return group.lines.contains { state(lyrics, line: $0, time: time) == .active }
    }

    /// Blur in pt for the row at `index`; 0 while scrolling by hand and for rows being sung.
    static func blur(items: [Item], lyrics: Lyrics, index: Int, anchor: Int?, time: Double, manual: Bool) -> Double {
        guard !manual, lyrics.sync != .plain else { return 0 }
        if isActive(lyrics, items[index], time: time) { return 0 }
        return distanceBlur(items: items, index: index, anchor: anchor)
    }

    /// The blur of a row that isn't being sung, by its distance from the held row.
    static func distanceBlur(items: [Item], index: Int, anchor: Int?) -> Double {
        let a = anchor ?? -1
        let d = index - a
        if d < 0 { return min(blurMax, pastBlurBase + blurStep * Double(-d - 1)) }
        if d == 0 { return upcomingBlurBase }
        if d == 1, a >= 0, case .dots = items[a] { return afterDotsBlur }
        return min(blurMax, upcomingBlurBase + blurStep * Double(d - 1))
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

    /// Where a word's letters stand (0.57.1), piece by piece. `glyphs`: what is drawn, each for the text from `index`
    /// on; `lengths`: how much text each letter is. A letter drawn together with the one before it stands where that does.
    static func letterPlaces(glyphs: [(index: Int, x: Double)], lengths: [[Int]]) -> [[Double]] {
        var start = 0, last = 0.0
        return lengths.map { piece in
            piece.map { length in
                let own = glyphs.filter { $0.index >= start && $0.index < start + length }
                start += length
                last = own.map(\.x).min() ?? last
                return last
            }
        }
    }

    /// Start and end of piece `k` of a line. Real times when the line has them (a piece ends
    /// where the next begins; the last one at the line's end); otherwise split by length.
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

    /// Where the fill's white front is, in widths of the piece: -edge before it (nothing lit),
    /// 1 when sung (all lit).
    static func fillFront(span: (start: Double, end: Double), time: Double) -> Double {
        let length = span.end - span.start
        let p = length > 0 ? min(1, max(0, (time - span.start) / length)) : (time >= span.start ? 1 : 0)
        return -fillEdge + (1 + fillEdge) * p
    }

    /// The gradient of letter `i` of `n` in that letter's own width: white up to `from`, dim from `to`.
    static func letterFill(front: Double, letter i: Int, count n: Int) -> (from: Double, to: Double) {
        let from = (front - Double(i) / Double(n)) * Double(n)
        return (from, from + fillEdge * Double(n))
    }

    /// Letter wave 0...1 (smoothstep): rises over `letterRise` until the fill reaches the letter's
    /// middle, then settles over `letterSettle`. The view lifts the letter 3 pt, grows it 8 % and
    /// adds the glow, all times this.
    static func letterLift(span: (start: Double, end: Double), letter i: Int, count n: Int, time: Double) -> Double {
        let middle = span.start + (span.end - span.start) * (Double(i) + 0.5) / Double(max(n, 1))
        var x: Double
        if time < middle - letterRise { return 0 }
        if time < middle { x = (time - (middle - letterRise)) / letterRise } else { x = 1 - (time - middle) / letterSettle }
        x = min(1, max(0, x))
        return x * x * (3 - 2 * x)
    }
}
