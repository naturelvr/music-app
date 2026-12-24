import Foundation
import Testing
@testable import LyricsLogic

private func close(_ a: Double, _ b: Double, _ tolerance: Double = 1e-6) -> Bool { abs(a - b) <= tolerance }

/// Made-up lyrics in the sources' formats.
private let ttml = """
<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><head><metadata>\
<ttm:agent type="person" xml:id="v1"><ttm:name type="full">Someone</ttm:name></ttm:agent>\
<songwriters><songwriter>Some Writer</songwriter></songwriters></metadata></head><body dur="3:20.046">\
<div begin="1.5" end="9"><p begin="1.500" end="4.000" ttm:agent="v1"><span begin="1.500" end="1.900">It\u{2019}s</span> \
<span begin="1.900" end="2.200">rain</span><span begin="2.200" end="2.600">ing</span> <span begin="2.600" end="3.000">&amp;</span> \
<span begin="3.000" end="3.200">cold</span></p>\
<p begin="1:05.250" end="1:09.000"><span begin="1:05.250" end="1:06.000">Stay</span> <span begin="1:06.000" end="1:06.800">here</span> \
<span ttm:role="x-bg"><span begin="1:07.000" end="1:07.500">(stay</span> <span begin="1:07.500" end="1:08.400">here)</span></span></p>\
<p begin="0:30.000" end="0:32.000"><span begin="0:30.000" end="0:31.000">Second</span><span ttm:role="x-translation">Zweite</span></p>\
</div></body></tt>
"""

@Suite("Better Lyrics' files")
struct LyricsTTMLTests {
    @Test("Words, syllables, background vocals, the order and the length")
    func words() throws {
        let file = try #require(LyricsTTML.read(ttml))
        #expect(close(try #require(file.seconds), 200.046))
        #expect(file.lines.map(\.text) == ["It\u{2019}s raining & cold", "Second", "Stay here", "stay here"])
        #expect(file.lines.map(\.isBackground) == [false, false, false, true])
        let first = file.lines[0]
        #expect(first.words.map(\.text) == ["It\u{2019}s", "rain", "ing", "&", "cold"])
        #expect(first.words.map(\.spaceAfter) == [true, false, true, true, false])
        #expect(close(first.start, 1.5) && close(first.end, 4) && close(first.words[2].start, 2.2))
        // The line ends with its last word, not with the background vocals behind it.
        #expect(close(file.lines[2].start, 65.25) && close(file.lines[2].end, 66.8))
        #expect(close(file.lines[3].start, 67) && close(file.lines[3].end, 68.4))
        #expect(LyricsQuery.timed(file.lines, word: .betterWord, line: .betterLine)?.sync == .word)
    }

    @Test("Line timing: the text stands in the line itself")
    func lines() throws {
        let file = try #require(LyricsTTML.read("""
        <tt xmlns="http://www.w3.org/ns/ttml"><body><div>
        <p begin="10.0" end="12.0">One  line</p>
        <p begin="13.0" end="15.0">Another</p>
        </div></body></tt>
        """))
        #expect(file.lines.map(\.text) == ["One line", "Another"])
        #expect(file.lines.allSatisfy { $0.words.isEmpty })
        #expect(file.seconds == nil)
        #expect(LyricsQuery.timed(file.lines, word: .betterWord, line: .betterLine)?.source == .betterLine)
    }

    @Test("Broken or empty files give nothing")
    func broken() {
        #expect(LyricsTTML.read("") == nil)
        #expect(LyricsTTML.read("<tt><body><p begin=\"1\">cut") == nil)
        #expect(LyricsTTML.read("<tt><body><div></div></body></tt>") == nil)
        #expect(LyricsTTML.read("<tt><body><p>No time</p></body></tt>") == nil)
    }

    @Test("Times")
    func times() {
        #expect(LyricsTTML.seconds("27.395") == 27.395)
        #expect(close(LyricsTTML.seconds("2:19.610")!, 139.61))
        #expect(close(LyricsTTML.seconds("1:00:01.5")!, 3601.5))
        #expect(LyricsTTML.seconds("4.5s") == 4.5)
        #expect(LyricsTTML.seconds("") == nil && LyricsTTML.seconds("a:b") == nil && LyricsTTML.seconds("-1") == nil)
    }
}

@Suite("Lastwave's answers")
struct LastwaveTests {
    private func answer(_ lines: String) throws -> LastwaveAnswer {
        try JSONDecoder().decode(LastwaveAnswer.self, from: Data("""
        {"id": 1, "title": "Song", "artist": "Someone", "durationMs": 200400, "syncType": "word", "source": "lastwave", "lines": [\(lines)]}
        """.utf8))
    }

    @Test("Spaces behind the words, in front of them, or only in the line", arguments: [
        #"{"text": "Go ", "start": 1000}, {"text": "slow", "start": 1200}, {"text": "ly ", "start": 1500}, {"text": "now", "start": 1900}"#,
        #"{"text": "Go", "start": 1000}, {"text": " slow", "start": 1200}, {"text": "ly", "start": 1500}, {"text": " now", "start": 1900}"#,
        #"{"text": "Go", "start": 1000}, {"text": "slow", "start": 1200}, {"text": "ly", "start": 1500}, {"text": "now", "start": 1900}"#,
    ])
    func spaces(_ words: String) throws {
        let found = try answer(#"{"start": 990, "end": 2500, "text": "Go slowly now", "isBg": false, "words": [\#(words)]}"#)
        let line = try #require(found.lyricLines.first)
        #expect(line.words.map(\.text) == ["Go", "slow", "ly", "now"])
        #expect(line.words.dropLast().map(\.spaceAfter) == [true, false, true])
        #expect(close(line.start, 1) && close(line.end, 2.5))
        #expect(found.seconds == 200.4)
    }

    @Test("Background vocals lose their brackets; a line without words stays")
    func background() throws {
        let lines = try answer("""
        {"start": 1000, "end": 2000, "text": "Stay", "words": [{"text": "Stay", "start": 1000}]},
        {"start": 1500, "end": 2600, "text": "(stay here)", "isBg": true, "words": [{"text": "(stay ", "start": 1500}, {"text": "here)", "start": 1900}]},
        {"start": 3000, "text": "Eh-eh", "isBg": false}
        """).lyricLines
        #expect(lines.map(\.text) == ["Stay", "stay here", "Eh-eh"])
        #expect(lines.map(\.isBackground) == [false, true, false])
        #expect(lines[1].words.map(\.text) == ["stay", "here"])
        #expect(lines[2].words.isEmpty && close(lines[2].end, 3 + LyricsTiming.lastLineLength))
    }
}

@Suite("Does a timing belong to the song")
struct LyricsCheckTests {
    private static let text = ["The street is quiet now", "I leave the window open", "And count the passing lights",
                               "You said the night was ours", "So stay until the morning", "We never close our eyes", "Until the lights go out"]
    private let song = LyricsQuery.Wanted(title: "Song", artist: "Someone", seconds: 200)

    private func lrc(_ shift: Double, _ text: [String] = Self.text) -> String {
        text.enumerated().map { String(format: "[00:%05.2f]%@", 5 + Double($0.offset) * 5 + shift, $0.element) }.joined(separator: "\n")
    }

    /// Word by word, every word 0.3 s.
    private func words(_ shift: Double, _ text: [String] = Self.text) -> [LyricLine] {
        text.enumerated().map { index, line in
            let start = 5 + Double(index) * 5 + shift
            let words = line.split(separator: " ").enumerated().map { LyricWord(text: String($0.element), start: start + Double($0.offset) * 0.3) }
            return LyricLine(text: line, start: start, end: start + 4, words: words)
        }
    }

    @Test("Passes up to 0.4 s off, not beyond: another version of the song")
    func distance() throws {
        let check = LyricsCheck(song: song, synced: [lrc(0), lrc(0.1), lrc(-0.1)])
        #expect(check.entries.count == 3)
        #expect(check.accepts(words(0.05), seconds: nil).isGood)
        #expect(check.accepts(words(0.35), seconds: nil).isGood)
        #expect(!check.accepts(words(0.6), seconds: 200).isGood)
        #expect(!check.accepts(words(9.8), seconds: 200).isGood)
        #expect(close(try #require(check.fit(words(0))).distance, 0.1, 0.02))
    }

    @Test("One wrong entry among several doesn't matter")
    func outvoted() {
        let check = LyricsCheck(song: song, synced: [lrc(0), lrc(7), lrc(0.2)])
        #expect(check.accepts(words(0), seconds: nil).isGood)
        #expect(!check.accepts(words(7), seconds: nil).isGood)
    }

    @Test("Other words, or only a few of them: another song")
    func otherText() {
        let check = LyricsCheck(song: song, synced: [lrc(0)])
        let other = ["Nothing here fits at all", "Every word is different", "Twenty apples on a tree", "Fast cars and loud trains", "Bring me some water"]
        #expect(!check.accepts(words(0, other), seconds: 200).isGood)
        #expect(!check.accepts(words(0, Array(Self.text.prefix(2))), seconds: 200).isGood)
    }

    @Test("Brackets, case, accents, syllables and a missing line don't matter")
    func writing() {
        let check = LyricsCheck(song: song, synced: [lrc(0, Self.text.map { $0.uppercased() + " (oh)" })])
        var lines = words(0)
        lines.remove(at: 3)
        lines[0] = LyricLine(text: "Thé street is quiet now", start: 5, end: 9, words: [
            LyricWord(text: "Thé", start: 5), LyricWord(text: "street", start: 5.3), LyricWord(text: "is", start: 5.6),
            LyricWord(text: "qui", start: 5.9, spaceAfter: false), LyricWord(text: "et", start: 6), LyricWord(text: "now", start: 6.2)])
        #expect(check.accepts(lines, seconds: nil).isGood)
    }

    @Test("Nothing to compare with: the length decides")
    func length() {
        let check = LyricsCheck(song: song, synced: ["no timing here"])
        #expect(check.entries.isEmpty)
        #expect(check.accepts(words(0), seconds: 201.5).isGood)
        #expect(!check.accepts(words(0), seconds: 204).isGood)
        #expect(!check.accepts(words(0), seconds: nil).isGood)
    }

    @Test("The same entry sent in twice counts once, and there are at most eight")
    func entries() {
        // Longer than the first lines that are compared.
        let long = lrc(0, Self.text + Self.text)
        #expect(LyricsCheck(song: song, synced: [long, long, long + "\n[03:00.00]More"]).entries.count == 1)
        #expect(LyricsCheck(song: song, synced: (0..<20).map { lrc(Double($0)) }).entries.count == LyricsCheck.mostEntries)
    }
}

@Suite("The same song in another source")
struct SameLyricsSongTests {
    private let song = LyricsQuery.Wanted(title: "Dreams", artist: "Fleetwood Mac", seconds: 258)

    @Test("Remasters and guests are the same song")
    func same() {
        #expect(LyricsQuery.isSame(title: "Dreams", artist: "Fleetwood Mac", seconds: 257.8, as: song))
        #expect(LyricsQuery.isSame(title: "Dreams - 2004 Remaster", artist: "fleetwood mac", seconds: 259, as: song))
        #expect(LyricsQuery.isSame(title: "Dreams (Remastered)", artist: "Fleetwood Mac, Stevie Nicks", seconds: nil, as: song))
    }

    @Test("Live versions, other artists, other titles and other lengths aren't")
    func different() {
        #expect(!LyricsQuery.isSame(title: "Dreams (Live)", artist: "Fleetwood Mac", seconds: 258, as: song))
        #expect(!LyricsQuery.isSame(title: "Dreams", artist: "The Cranberries", seconds: 258, as: song))
        #expect(!LyricsQuery.isSame(title: "Dream", artist: "Fleetwood Mac", seconds: 258, as: song))
        #expect(!LyricsQuery.isSame(title: "Dreams", artist: "Fleetwood Mac", seconds: 262, as: song))
        #expect(!LyricsQuery.isSame(title: nil, artist: "Fleetwood Mac", seconds: 258, as: song))
    }

    @Test("Every source has a name and a link to show")
    func credits() {
        for source in LyricsSource.allCases {
            #expect(!source.credit.name.isEmpty)
            #expect(URL(string: source.credit.address)?.scheme == "https")
        }
    }
}
