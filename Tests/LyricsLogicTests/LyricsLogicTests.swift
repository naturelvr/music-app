import Foundation
import Testing
@testable import LyricsLogic

private func close(_ a: Double, _ b: Double, _ tolerance: Double = 1e-9) -> Bool { abs(a - b) <= tolerance }

private func lineLyrics(_ starts: [Double]) -> Lyrics {
    let lrc = starts.enumerated().map { index, s in
        let m = Int(s) / 60, sec = s - Double(m * 60)
        return String(format: "[%02d:%05.2f]Line %d", m, sec, index)
    }.joined(separator: "\n")
    return Lyrics(sync: .line, source: .lrclibLine, lines: LyricsParsing.lrc(lrc))
}

@Suite("LRC")
struct LRCTests {
    @Test("Lines, metadata skipped, sorted, end at next line")
    func basic() {
        let lines = LyricsParsing.lrc("[ar:Someone]\n[00:12.50]Second\n[00:01.24] First \n[01:02.345]Third")
        #expect(lines.map(\.text) == ["First", "Second", "Third"])
        #expect(close(lines[0].start, 1.24))
        #expect(close(lines[0].end, 12.5))
        #expect(close(lines[2].start, 62.345))
        #expect(close(lines[2].end, 62.345 + LyricsTiming.lastLineLength))
    }

    @Test("An empty timed line ends the line before it; repeated stamps repeat the line")
    func emptyAndRepeat() {
        let lines = LyricsParsing.lrc("[00:01.00]A\n[00:03.00]\n[00:10.00][00:20.00]B")
        #expect(lines.map(\.text) == ["A", "B", "B"])
        #expect(close(lines[0].end, 3))
        #expect(close(lines[1].start, 10))
        #expect(close(lines[2].start, 20))
    }

    @Test("Timestamps: forms accepted and rejected")
    func timestamps() {
        #expect(LyricsParsing.timestamp("01:02") == 62)
        #expect(close(LyricsParsing.timestamp("00:01.5")!, 1.5))
        #expect(close(LyricsParsing.timestamp("00:01:50")!, 1.5))
        #expect(LyricsParsing.timestamp("ar") == nil)
        #expect(LyricsParsing.timestamp("ti:Song") == nil)
        #expect(LyricsParsing.timestamp("00:75.00") == nil)
    }
}

@Suite("Lyricsfile")
struct LyricsfileTests {
    static let sample = """
    version: '1.0'
    metadata:
      title: Song
      artist: Someone
      duration_ms: 353000
    lines:
    - text: Is this the 'one'
      start_ms: 1240
      end_ms: 5767
      words:
      - text: 'Is '
        start_ms: 1240
      - text: 'this '
        start_ms: 1334
      - text: "the "
        start_ms: 1590
      - text: '''one'''
        start_ms: 2017
    - text: Next line
      start_ms: 7340
      end_ms: 12479
      words:
      - text: Next
        start_ms: 7340
      - text: line
        start_ms: 7812
    """

    @Test("Lines with times in seconds and their words")
    func parses() throws {
        let lines = try #require(LyricsParsing.lyricsfile(Self.sample))
        #expect(lines.count == 2)
        #expect(lines[0].text == "Is this the 'one'")
        #expect(close(lines[0].start, 1.24))
        #expect(close(lines[0].end, 5.767))
        #expect(lines[0].words.map(\.text) == ["Is", "this", "the", "'one'"])
        #expect(close(lines[0].words[3].start, 2.017))
        #expect(lines[0].words.map(\.spaceAfter) == [true, true, true, false])
        #expect(lines[1].words.map(\.text) == ["Next", "line"])
        #expect(close(lines[1].words[1].start, 7.812))
    }

    @Test("No lines list -> nil; a line without words keeps an empty list")
    func edges() throws {
        #expect(LyricsParsing.lyricsfile("version: '1.0'\nmetadata:\n  title: x") == nil)
        let lines = try #require(LyricsParsing.lyricsfile("lines:\n- text: Only\n  start_ms: 500\n"))
        #expect(lines.count == 1)
        #expect(lines[0].words.isEmpty)
        #expect(close(lines[0].end, 0.5 + LyricsTiming.lastLineLength))
    }

    @Test("Quoted scalars")
    func unquote() {
        #expect(LyricsParsing.unquote("'it''s'") == "it's")
        #expect(LyricsParsing.unquote("\"a\\\"b\"") == "a\"b")
        #expect(LyricsParsing.unquote("\"\\u0161\"") == "š")
        #expect(LyricsParsing.unquote("plain") == "plain")
    }
}

private func groupLine(_ index: Int) -> LyricsTiming.Item {
    .group(LyricsTiming.Group(main: index, background: []))
}

@Suite("Lyrics items and the held line")
struct LyricsItemTests {
    @Test("Dots before a gap of 5 s or more (and before a late first line)")
    func dots() {
        let lyrics = lineLyrics([9, 13, 17.5, 30])
        let items = LyricsTiming.items(lyrics)
        // 9 - 0 >= 5: dots first. 13 - min(13, 9 + 3.8) = 0.2: none. 30 - (17.5 + 3.8) = 8.7: dots.
        #expect(items.count == 6)
        guard case let .dots(s0, e0) = items[0], case let .dots(s4, e4) = items[4] else {
            Issue.record("dots expected at 0 and 4"); return
        }
        #expect(close(s0, 0) && close(e0, 8.7, 1e-6))
        #expect(close(s4, 21.3, 1e-6) && close(e4, 29.7, 1e-6))
        #expect(Array(items[1...3]) == [groupLine(0), groupLine(1), groupLine(2)])
        #expect(items[5] == groupLine(3))
    }

    @Test("Plain text: no dots, nothing held")
    func plain() {
        let lyrics = Lyrics(sync: .plain, source: .youtube, lines: LyricsParsing.plain("A\n\nB"))
        let items = LyricsTiming.items(lyrics)
        #expect(items == [groupLine(0), groupLine(1)])
        #expect(LyricsTiming.anchor(items, lyrics, time: 100) == nil)
    }

    @Test("Held row: the last one started when none is being sung")
    func anchor() {
        let lyrics = lineLyrics([9, 13])
        let items = LyricsTiming.items(lyrics)
        #expect(LyricsTiming.anchor(items, lyrics, time: -1) == nil)
        #expect(LyricsTiming.anchor(items, lyrics, time: 0) == 0)
        #expect(LyricsTiming.anchor(items, lyrics, time: 9) == 1)
        #expect(LyricsTiming.anchor(items, lyrics, time: 13) == 2)
        #expect(LyricsTiming.anchor(items, lyrics, time: 30) == 2)
    }

    @Test("Line sync holds a line at most 3.8 s")
    func hold() {
        let lyrics = lineLyrics([0, 20])
        #expect(close(LyricsTiming.lineEnd(lyrics, 0), 3.8))
        #expect(LyricsTiming.state(lyrics, line: 0, time: 3.5) == .active)
        #expect(LyricsTiming.state(lyrics, line: 0, time: 4) == .done)
        #expect(LyricsTiming.state(lyrics, line: 1, time: 4) == .upcoming)
    }
}

@Suite("Background vocals")
struct BackgroundTests {
    static let lyrics: Lyrics = {
        let lrc = "[00:01.00]Main one\n[00:03.00](Back one)\n[00:05.00]Main two\n[00:07.00]Not (really) back"
        return Lyrics(sync: .line, source: .lrclibLine, lines: LyricsParsing.markBackground(LyricsParsing.lrc(lrc)))
    }()

    @Test("Bracketed lines become background, without brackets, under the line before")
    func marked() {
        #expect(Self.lyrics.lines.map(\.isBackground) == [false, true, false, false])
        #expect(Self.lyrics.lines[1].text == "Back one")
        #expect(LyricsTiming.groups(Self.lyrics) == [
            LyricsTiming.Group(main: 0, background: [1]), LyricsTiming.Group(main: 2, background: []),
            LyricsTiming.Group(main: 3, background: [])])
    }

    @Test("Word pieces lose the brackets too; the first line never becomes background")
    func pieces() {
        let line = LyricLine(text: "(Do I wanna)", start: 5, end: 6, words: [
            LyricWord(text: "(Do", start: 5), LyricWord(text: "I", start: 5.3), LyricWord(text: "wanna)", start: 5.6)])
        let first = LyricLine(text: "(Intro)", start: 0, end: 1, words: [])
        let out = LyricsParsing.markBackground([first, line])
        #expect(!out[0].isBackground)
        #expect(out[1].words.map(\.text) == ["Do", "I", "wanna"])
    }

    @Test("Brackets at the end of a line split off, with their own word times")
    func trailing() {
        let line = LyricLine(text: "When you cry (when you cry)", start: 10, end: 14, words: [
            LyricWord(text: "When", start: 10), LyricWord(text: "you", start: 10.4), LyricWord(text: "cry", start: 10.8),
            LyricWord(text: "(when", start: 12), LyricWord(text: "you", start: 12.4), LyricWord(text: "cry)", start: 12.8)])
        let out = LyricsParsing.markBackground([line])
        #expect(out.count == 2)
        #expect(out[0].text == "When you cry" && !out[0].isBackground)
        #expect(out[0].words.map(\.text) == ["When", "you", "cry"])
        #expect(close(out[0].end, 12))
        #expect(out[1].text == "when you cry" && out[1].isBackground)
        #expect(out[1].words.map(\.text) == ["when", "you", "cry"])
        #expect(close(out[1].start, 12) && close(out[1].end, 14))
    }

    @Test("Brackets at the start split off and start the row; line sync lights both together")
    func leading() {
        let lrc = "[00:01.00](Ooh) Here we go\n[00:05.00]Next"
        let lyrics = Lyrics(sync: .line, source: .lrclibLine, lines: LyricsParsing.markBackground(LyricsParsing.lrc(lrc)))
        #expect(lyrics.lines.map(\.text) == ["Here we go", "Ooh", "Next"])
        #expect(lyrics.lines.map(\.isBackground) == [false, true, false])
        #expect(close(lyrics.lines[1].start, 1) && close(lyrics.lines[1].end, lyrics.lines[0].end))
        let words = LyricLine(text: "(Ooh) Here", start: 1, end: 3, words: [
            LyricWord(text: "(Ooh)", start: 1), LyricWord(text: "Here", start: 2)])
        let split = LyricsParsing.markBackground([words])
        #expect(close(split[0].start, 2) && split[1].words.map(\.text) == ["Ooh"])
        let lyrics2 = Lyrics(sync: .word, source: .lrclibWord, lines: split)
        #expect(close(LyricsTiming.start(LyricsTiming.items(lyrics2)[0], lyrics2), 1))
    }

    @Test("Brackets in the middle, or nested, stay in the line")
    func middle() {
        let lines = LyricsParsing.markBackground(LyricsParsing.plain("I (really) do\nOh (a (b))"))
        #expect(lines.map(\.text) == ["I (really) do", "Oh (a (b))"])
    }

    @Test("A row is held until its background vocals end, even after the next line starts")
    func held() {
        let main = LyricLine(text: "Main", start: 0, end: 2, words: [])
        let back = LyricLine(text: "back", start: 1.5, end: 4, words: [], isBackground: true)
        let next = LyricLine(text: "Next", start: 3, end: 5, words: [])
        let lyrics = Lyrics(sync: .word, source: .lrclibWord, lines: [main, back, next])
        let items = LyricsTiming.items(lyrics)
        #expect(items.count == 2)
        #expect(close(LyricsTiming.groupEnd(lyrics, LyricsTiming.Group(main: 0, background: [1])), 4))
        #expect(LyricsTiming.anchor(items, lyrics, time: 3.5) == 0)
        #expect(LyricsTiming.anchor(items, lyrics, time: 4.1) == 1)
        #expect(LyricsTiming.state(lyrics, line: 2, time: 3.5) == .active)
    }
}

@Suite("Lyrics blur")
struct LyricsBlurTests {
    @Test("Past 1.2 + 1.1 per row up, next 0.6 + 1.1 per row down, max 4; sung rows and hand scroll sharp")
    func blur() {
        let lyrics = lineLyrics([0, 2, 4, 6, 8, 10, 12])
        let items = LyricsTiming.items(lyrics)
        func b(_ i: Int, manual: Bool = false) -> Double {
            LyricsTiming.blur(items: items, lyrics: lyrics, index: i, anchor: 2, time: 4.5, manual: manual)
        }
        #expect(close(b(1), 1.2))
        #expect(close(b(0), 2.3))
        #expect(b(2) == 0)
        #expect(close(b(3), 0.6))
        #expect(close(b(4), 1.7))
        #expect(close(b(6), 3.9))
        #expect(b(4, manual: true) == 0)
    }

    @Test("The row after the dots is 0.6")
    func afterDots() {
        let lyrics = lineLyrics([9, 11])
        let items = LyricsTiming.items(lyrics)
        #expect(close(LyricsTiming.blur(items: items, lyrics: lyrics, index: 1, anchor: 0, time: 2, manual: false), 0.6))
    }

    @Test("Dots fill one after another")
    func dotsFill() {
        let d = LyricsTiming.dots(start: 0, end: 9, time: 4.5)
        #expect(d.shown)
        #expect(d.fill.map { ($0 * 100).rounded() / 100 } == [1, 0.5, 0])
        #expect(!LyricsTiming.dots(start: 0, end: 9, time: 9).shown)
    }
}

@Suite("Word fill and letter wave")
struct WordTests {
    static let lyrics: Lyrics = {
        let line = LyricLine(text: "a b c", start: 10, end: 13,
                             words: [LyricWord(text: "a", start: 10), LyricWord(text: "b", start: 10.5),
                                     LyricWord(text: "c", start: 12)])
        return Lyrics(sync: .word, source: .lrclibWord, lines: [line])
    }()

    @Test("Real word times: a word ends where the next starts, the last at the line end")
    func spans() {
        let s = { LyricsTiming.wordSpan(Self.lyrics, line: 0, word: $0, count: 3) }
        #expect(s(0).start == 10 && s(0).end == 10.5)
        #expect(s(1).start == 10.5 && s(1).end == 12)
        #expect(s(2).start == 12 && s(2).end == 13)
    }

    @Test("Pieces: syllables without a trailing space join the next into one word")
    func pieces() {
        let line = LyricLine(text: "Wonderful day", start: 0, end: 3, words: [
            LyricWord(text: "Won", start: 0, spaceAfter: false), LyricWord(text: "der", start: 0.3, spaceAfter: false),
            LyricWord(text: "ful", start: 0.6, spaceAfter: true), LyricWord(text: "day", start: 1, spaceAfter: false)])
        let p = LyricsTiming.pieces(line)
        #expect(p.texts == ["Won", "der", "ful", "day"])
        #expect(p.groups == [[0, 1, 2], [3]])
        let plain = LyricsTiming.pieces(LyricLine(text: "a  b c", start: 0, end: 1, words: []))
        #expect(plain.texts == ["a", "b", "c"])
        #expect(plain.groups == [[0], [1], [2]])
    }

    @Test("No word times: the line is split evenly")
    func even() {
        let lyrics = lineLyrics([0, 3])
        let span = LyricsTiming.wordSpan(lyrics, line: 0, word: 1, count: 2)
        #expect(close(span.start, 1.5) && close(span.end, 3))
    }

    @Test("Fill front: -0.18 before the word, 1 when sung")
    func front() {
        let span = (start: 10.0, end: 11.0)
        #expect(close(LyricsTiming.fillFront(span: span, time: 9), -0.18))
        #expect(close(LyricsTiming.fillFront(span: span, time: 10.5), 0.41))
        #expect(close(LyricsTiming.fillFront(span: span, time: 12), 1))
    }

    @Test("Letter gradient in the letter's own width")
    func letterFill() {
        // Front at 0.5 of a 4-letter word: letter 1 (0.25...0.5) is white up to its end.
        let f = LyricsTiming.letterFill(front: 0.5, letter: 1, count: 4)
        #expect(close(f.from, 1) && close(f.to, 1.72))
        #expect(LyricsTiming.letterFill(front: -0.18, letter: 0, count: 4).to <= 0.0000001)
    }

    @Test("Letter wave: rises 0.12 s up to the letter's middle, settles over 0.45 s")
    func wave() {
        let span = (start: 10.0, end: 11.0)
        // 2 letters: middles at 10.25 and 10.75.
        func l(_ t: Double, _ i: Int = 0) -> Double { LyricsTiming.letterLift(span: span, letter: i, count: 2, time: t) }
        #expect(l(10.1) == 0)
        #expect(close(l(10.19), 0.5))
        #expect(l(10.25) == 1)
        #expect(close(l(10.475), 0.5, 1e-9))
        #expect(l(10.75) == 0)
        #expect(l(10.75, 1) == 1)
    }
}

@Suite("Lyrics query")
struct LyricsQueryTests {
    @Test("Titles lose video noise, feat. and the artist prefix")
    func titles() {
        #expect(LyricsQuery.cleanTitle("Song (Official Video)", artist: "A") == "Song")
        #expect(LyricsQuery.cleanTitle("Song [Lyrics]", artist: "A") == "Song")
        #expect(LyricsQuery.cleanTitle("Song (feat. B)", artist: "A") == "Song")
        #expect(LyricsQuery.cleanTitle("Song feat. B", artist: "A") == "Song")
        #expect(LyricsQuery.cleanTitle("Queen - Bohemian Rhapsody (Remastered 2011)", artist: "Queen") == "Bohemian Rhapsody")
        #expect(LyricsQuery.cleanTitle("Song (Live)", artist: "A") == "Song (Live)")
        #expect(LyricsQuery.cleanTitle("Up - Down", artist: "A") == "Up - Down")
    }

    @Test("First artist")
    func artists() {
        #expect(LyricsQuery.primaryArtist("A, B & C") == "A")
        #expect(LyricsQuery.primaryArtist("A & B") == "A")
        #expect(LyricsQuery.primaryArtist("A - Topic") == "A")
        #expect(LyricsQuery.primaryArtist("Simon & Garfunkel") == "Simon")
    }

    @Test("Source order: word, line, YouTube plain, LRCLIB plain")
    func order() {
        let words = "lines:\n- text: Hi\n  start_ms: 0\n  words:\n  - text: Hi\n    start_ms: 0\n"
        #expect(LyricsQuery.choose(lyricsfile: words, synced: "[00:01.00]Hi", plain: "Hi", instrumental: false, youtubePlain: "Hi")?.source == .lrclibWord)
        #expect(LyricsQuery.choose(lyricsfile: "lines:\n- text: Hi\n  start_ms: 0\n", synced: "[00:01.00]Hi", plain: "Hi", instrumental: false, youtubePlain: "Hi")?.source == .lrclibLine)
        #expect(LyricsQuery.choose(lyricsfile: nil, synced: nil, plain: "Hi", instrumental: false, youtubePlain: "Yo")?.source == .youtube)
        #expect(LyricsQuery.choose(lyricsfile: nil, synced: nil, plain: "Hi", instrumental: false, youtubePlain: nil)?.source == .lrclibPlain)
        #expect(LyricsQuery.choose(lyricsfile: nil, synced: "[00:01.00]Hi", plain: "Hi", instrumental: true, youtubePlain: nil) == nil)
        #expect(LyricsQuery.choose(lyricsfile: nil, synced: nil, plain: nil, instrumental: false, youtubePlain: nil) == nil)
    }
}
