import Testing
@testable import BrowseLogic

@Suite("Film bars")
struct FilmBarsTests {
    private func rows(top: Int, bottom: Int, of height: Int = 720) -> [UInt8] {
        (0..<height).map { $0 < top || $0 >= height - bottom ? 3 : 120 }
    }

    @Test("A wide film in a 16:9 picture: both bars and their soft edge")
    func film() {
        #expect(FilmBars.cut(rows: rows(top: 87, bottom: 87)) == 89)
    }

    @Test("A 16:9 video in YouTube's 4:3 still")
    func container() {
        #expect(FilmBars.cut(rows: rows(top: 60, bottom: 60, of: 480)) == 62)
    }

    @Test("Dark picture next to one bar: only the bar's thickness goes")
    func uneven() {
        #expect(FilmBars.cut(rows: rows(top: 60, bottom: 140)) == 62)
    }

    @Test("Black on one side only isn't a bar")
    func oneSide() {
        #expect(FilmBars.cut(rows: rows(top: 0, bottom: 90)) == 0)
    }

    @Test("Hardly any black, almost all black, nothing at all")
    func extremes() {
        #expect(FilmBars.cut(rows: rows(top: 5, bottom: 5)) == 0)
        #expect(FilmBars.cut(rows: rows(top: 250, bottom: 250)) == 0)
        #expect(FilmBars.cut(rows: [UInt8](repeating: 0, count: 720)) == 0)
        #expect(FilmBars.cut(rows: []) == 0)
    }
}
