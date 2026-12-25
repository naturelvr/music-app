import Foundation

/// A line change (0.49.0; since 0.57.0 with the times of the Linux app, `57-1-line-to-line.html`): the page goes on
/// to the next line, and every row further down follows a little later. Every row has its own place on the way, so nothing jumps when the next change comes meanwhile.
struct LyricsGlide: Equatable, Sendable {
    static let duration: Double = 0.73
    /// Each row starts this much later than the one above it, counted from the row before the held one, at most
    /// `mostSteps` times.
    static let delay: Double = 0.028
    static let mostSteps = 7

    let target: Double
    let held: Int
    private let delay: Double
    private let pageFrom: Double
    /// Where each row was: as if the page were there, for this row alone.
    private let rowsFrom: [Double]
    private var passed: Double = 0

    /// `page`: the scroll offset now; `lags`: how far each row still hangs behind it. `isOnePiece`: a jump of a few
    /// lines; over more than one line, rows that follow later run through each other.
    init(page: Double, lags: [Double], to target: Double, held: Int, isOnePiece: Bool = false) {
        self.target = target
        self.held = held
        delay = isOnePiece ? 0 : Self.delay
        pageFrom = page
        rowsFrom = lags.map { page - $0 }
    }

    mutating func advance(_ seconds: Double) {
        passed += max(0, seconds)
    }

    var isDone: Bool { passed >= Self.duration + Double(Self.mostSteps) * delay }

    /// The scroll offset.
    var page: Double { place(from: pageFrom, steps: 0) }

    /// How far below its place on the page the row is drawn. 0 at the end.
    func lag(_ row: Int) -> Double {
        guard rowsFrom.indices.contains(row) else { return 0 }
        return page - place(from: rowsFrom[row], steps: min(Self.mostSteps, max(0, row - held + 1)))
    }

    private func place(from: Double, steps: Int) -> Double {
        let share = Self.ease((passed - Double(steps) * delay) / Self.duration)
        return share == 1 ? target : from + (target - from) * share
    }

    /// cubic-bezier(.64, .09, .12, 1): softly off, softly in.
    static func ease(_ x: Double) -> Double {
        LyricsCurve.value(x, x1: 0.64, y1: 0.09, x2: 0.12, y2: 1)
    }
}

/// CSS's cubic-bezier.
enum LyricsCurve {
    static func value(_ x: Double, x1: Double, y1: Double, x2: Double, y2: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < 1 else { return 1 }
        func point(_ t: Double, _ a: Double, _ b: Double) -> Double {
            3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t
        }
        var low = 0.0, high = 1.0, t = x
        // Halving: always ends, also where the curve is steep.
        for _ in 0..<30 {
            if point(t, x1, x2) < x { low = t } else { high = t }
            t = (low + high) / 2
        }
        return point(t, y1, y2)
    }
}
