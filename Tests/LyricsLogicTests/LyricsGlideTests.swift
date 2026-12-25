import Testing
@testable import LyricsLogic

@Suite("From line to line")
struct LyricsGlideTests {
    private let frame = 1.0 / 120

    /// Places on screen of rows 61 pt apart, relative to the page's start.
    private func screen(_ glide: LyricsGlide, rows: Int) -> [Double] {
        (0..<rows).map { Double($0) * 61 - glide.page + glide.lag($0) }
    }

    @Test("Starts where everything is and ends at the line, every row in place")
    func ends() {
        var glide = LyricsGlide(page: 100, lags: Array(repeating: 0, count: 20), to: 161, held: 4)
        #expect(glide.page == 100 && (0..<20).allSatisfy { glide.lag($0) == 0 })
        var time = 0.0
        while !glide.isDone { glide.advance(frame); time += frame }
        #expect(glide.page == 161 && (0..<20).allSatisfy { glide.lag($0) == 0 })
        #expect(abs(time - 0.926) < 0.02)
    }

    @Test("Goes through the places in between, one way, without a big step")
    func steps() {
        var glide = LyricsGlide(page: 0, lags: Array(repeating: 0, count: 12), to: 61, held: 1)
        var last = screen(glide, rows: 12)
        var between = 0
        while !glide.isDone {
            glide.advance(frame)
            let now = screen(glide, rows: 12)
            for (a, b) in zip(last, now) {
                #expect(b <= a + 1e-9)
                #expect(a - b < 6)
            }
            if glide.page > 1, glide.page < 60 { between += 1 }
            last = now
        }
        #expect(between > 20)
    }

    @Test("Rows further down follow later, the held one too; those above go with the page")
    func order() {
        var glide = LyricsGlide(page: 0, lags: Array(repeating: 0, count: 20), to: 61, held: 3)
        glide.advance(0.3)
        #expect(glide.lag(0) == 0 && glide.lag(2) == 0)
        for row in 2..<9 { #expect(glide.lag(row + 1) > glide.lag(row)) }
        #expect(glide.lag(9) == glide.lag(15))
        #expect(glide.lag(99) == 0)
    }

    @Test("A jump of a few lines: every row goes with the page")
    func onePiece() {
        var glide = LyricsGlide(page: 0, lags: Array(repeating: 0, count: 20), to: 244, held: 6, isOnePiece: true)
        var time = 0.0
        while !glide.isDone {
            glide.advance(frame)
            time += frame
            #expect((0..<20).allSatisfy { abs(glide.lag($0)) < 1e-9 })
        }
        #expect(glide.page == 244 && abs(time - LyricsGlide.duration) < 0.02)
    }

    @Test("The next change on the way: no row jumps")
    func again() {
        var first = LyricsGlide(page: 0, lags: Array(repeating: 0, count: 20), to: 61, held: 1)
        first.advance(0.4)
        let next = LyricsGlide(page: first.page, lags: (0..<20).map(first.lag), to: 122, held: 2)
        for (a, b) in zip(screen(first, rows: 20), screen(next, rows: 20)) { #expect(abs(a - b) < 1e-9) }
        var end = next
        while !end.isDone { end.advance(frame) }
        #expect(end.page == 122 && (0..<20).allSatisfy { end.lag($0) == 0 })
    }

    @Test("The curve is the one from the demo")
    func curve() {
        #expect(LyricsGlide.ease(0) == 0 && LyricsGlide.ease(1) == 1 && LyricsGlide.ease(-1) == 0)
        #expect(LyricsGlide.ease(0.15) < 0.05 && LyricsGlide.ease(0.7) > 0.9)
        #expect(abs(LyricsReturn.ease(0.5) - LyricsCurve.value(0.5, x1: 0.45, y1: 0, x2: 0.15, y2: 1)) < 1e-12)
    }
}
