import Testing
@testable import LyricsLogic

@Suite("Lyrics: back to the playing line")
struct LyricsReturnTests {
    private static let frame = 1.0 / 120

    /// Every place on the way, until it is reached.
    private func run(from: Double, to: Double, target: (Double) -> Double) -> [Double] {
        var way = LyricsReturn(from: from, to: to)
        var places: [Double] = []
        for step in 1...1200 {
            let next = way.advance(Self.frame, target: target(Double(step) * Self.frame))
            places.append(next.y)
            if next.isDone { break }
        }
        return places
    }

    @Test("Longer ways take longer, up to a limit")
    func duration() {
        #expect(LyricsReturn.duration(distance: 0) == 0.55)
        #expect(LyricsReturn.duration(distance: 1300) == 1.05)
        #expect(LyricsReturn.duration(distance: -1300) == 1.05)
        #expect(LyricsReturn.duration(distance: 9000) == 1.15)
    }

    @Test("Arrives exactly, in the planned time, never backwards", arguments: [(900.0, 200.0), (0.0, 2400.0)])
    func arrives(from: Double, to: Double) {
        let places = run(from: from, to: to) { _ in to }
        #expect(places.last == to)
        let seconds = Double(places.count) * Self.frame
        #expect(abs(seconds - LyricsReturn.duration(distance: to - from)) < 0.03)
        for (a, b) in zip(places, places.dropFirst()) { #expect(to > from ? b >= a : b <= a) }
    }

    @Test("Starts and ends softly")
    func soft() {
        let places = run(from: 0, to: 1000) { _ in 1000 }
        let steps = zip(places, places.dropFirst()).map { $1 - $0 }
        let fastest = steps.max() ?? 0
        #expect(places[0] < 1)
        #expect(steps[0] < fastest / 10)
        #expect(steps[steps.count - 2] < fastest / 10)
    }

    @Test("A line change on the way is taken along without a jump")
    func lineChange() {
        let places = run(from: 0, to: 600) { $0 < 0.3 ? 600 : 661 }
        #expect(places.last == 661)
        let steady = run(from: 0, to: 600) { _ in 600 }
        let fastest = zip(steady, steady.dropFirst()).map { $1 - $0 }.max() ?? 0
        let steps = zip(places, places.dropFirst()).map { $1 - $0 }
        #expect((steps.max() ?? 0) < fastest * 1.5)
        #expect((steps.min() ?? 0) >= 0)
    }

    @Test("The curve")
    func curve() {
        #expect(LyricsReturn.ease(0) == 0)
        #expect(LyricsReturn.ease(1) == 1)
        #expect(LyricsReturn.ease(-1) == 0)
        #expect(LyricsReturn.ease(2) == 1)
        let values = (0...100).map { LyricsReturn.ease(Double($0) / 100) }
        #expect(values == values.sorted())
        #expect(values[50] > 0.6 && values[50] < 0.8)
    }
}
