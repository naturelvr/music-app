import Testing
@testable import LyricsLogic

/// Rows: line 0 (1...3), line 1 (4...6), dots, line 2 (12...14).
@Suite("What the lyrics show at a moment")
struct LyricsSnapshotTests {
    private let lyrics = Lyrics(sync: .word, source: .lrclibWord, lines: [
        LyricLine(text: "One", start: 1, end: 3, words: []),
        LyricLine(text: "Two", start: 4, end: 6, words: []),
        LyricLine(text: "Three", start: 12, end: 14, words: []),
    ])

    private func at(_ time: Double, lead: Double = LyricsTiming.lead, isRunning: Bool = true) -> LyricsSnapshot {
        let items = LyricsTiming.items(lyrics)
        return .make(lyrics, items, litEnds: LyricsTiming.litEnds(items, lyrics), time: time, lead: lead, isRunning: isRunning)
    }

    @Test("The page sets off before the line, the colours don't")
    func lead() {
        #expect(at(3.5).anchor == 0)
        #expect(at(3.7).anchor == 1 && at(3.7).lines[1] == .upcoming)
        #expect(at(3.7, lead: 0).anchor == 0)
        #expect(at(4).lines[1] == .active)
    }

    @Test("A sung line stays white until the next row begins; before the dots and at the end until its own end")
    func lit() {
        #expect(at(3.2).lines[0] == .settling(isLit: true))
        #expect(at(3.9).lines[0] == .done(isLit: true) && at(3.9).lines[0].isLit)
        #expect(at(4).lines[0] == .done(isLit: false) && at(4).lines[0].isDark)
        #expect(at(6.1).lines[1] == .settling(isLit: false))
        #expect(at(14.1).lines[2].isDark)
        #expect(!at(0).lines[0].isDark && !at(0).lines[0].isLit)
    }

    @Test("Paused a little before a line: the one above is dark already")
    func paused() {
        #expect(at(3.9, isRunning: false).lines[0].isDark)
        #expect(at(3.5, isRunning: false).lines[0].isLit)
    }

    @Test("Background vocals over the next line: white until they end")
    func background() {
        let long = Lyrics(sync: .word, source: .lrclibWord, lines: [
            LyricLine(text: "Main", start: 0, end: 2, words: []),
            LyricLine(text: "back", start: 1.5, end: 4, words: [], isBackground: true),
            LyricLine(text: "Next", start: 3, end: 5, words: []),
        ])
        let ends = LyricsTiming.litEnds(LyricsTiming.items(long), long)
        #expect(ends == [3, 4, 5])
    }

    @Test("Lines a jump went over change without a fade, until their next change")
    func passed() {
        let jumped = at(12.5).following(at(1.5), isJump: true)
        // The first one was white and fades; the second one never was.
        #expect(jumped.passed == [1])
        #expect(at(12.6).following(jumped, isJump: false) == jumped)
        let back = at(4.5).following(jumped, isJump: true)
        #expect(back.passed.isEmpty)
        let on = at(7).following(back, isJump: false)
        #expect(on.passed.isEmpty && on.lines[1].isDark)
        #expect(at(4).following(at(3.9), isJump: false).passed.isEmpty)
    }

    @Test("Letters stand where they are drawn, also two drawn as one and from right to left")
    func letterPlaces() {
        // "Yell|ow": two pieces of one word.
        let word = [(0, 0.0), (1, 14.5), (2, 30.0), (3, 37.0), (4, 44.0), (5, 60.0)].map { (index: $0.0, x: $0.1) }
        #expect(LyricsTiming.letterPlaces(glyphs: word, lengths: [[1, 1, 1, 1], [1, 1]]) == [[0, 14.5, 30, 37], [44, 60]])
        // An emoji of two units; two letters drawn as one.
        let joined = [(0, 0.0), (2, 20.0), (4, 34.0)].map { (index: $0.0, x: $0.1) }
        #expect(LyricsTiming.letterPlaces(glyphs: joined, lengths: [[2, 1, 1, 1]]) == [[0, 20, 20, 34]])
        let leftwards = [(1, 0.0), (0, 16.0)].map { (index: $0.0, x: $0.1) }
        #expect(LyricsTiming.letterPlaces(glyphs: leftwards, lengths: [[1, 1]]) == [[16, 0]])
    }
}
