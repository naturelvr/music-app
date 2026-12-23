import Foundation

/// The way back to the playing line after scrolling by hand (0.46.0, `46-1-lyrics-return.html`): one
/// movement of the whole page, slower the longer the way, with a soft start and end.
struct LyricsReturn: Equatable, Sendable {
    static let shortest: Double = 0.55
    static let longest: Double = 1.15
    /// Points of way that add one second.
    static let pointsPerSecond: Double = 2600
    /// How fast a line change on the way is taken along.
    private static let followRate: Double = 9
    private static let nearEnough: Double = 0.4

    private let from: Double
    private let duration: Double
    private var goal: Double
    private var passed: Double = 0

    init(from: Double, to goal: Double) {
        self.from = from
        self.goal = goal
        duration = Self.duration(distance: goal - from)
    }

    static func duration(distance: Double) -> Double {
        min(longest, shortest + abs(distance) / pointsPerSecond)
    }

    /// `seconds` later, with the playing line now at `target`: the new place, and whether it is reached.
    mutating func advance(_ seconds: Double, target: Double) -> (y: Double, isDone: Bool) {
        passed += seconds
        goal += (target - goal) * (1 - exp(-seconds * Self.followRate))
        let share = min(1, passed / duration)
        if share == 1, abs(target - goal) <= Self.nearEnough { return (target, true) }
        return (from + (goal - from) * Self.ease(share), false)
    }

    /// cubic-bezier(.45, 0, .15, 1).
    static func ease(_ x: Double) -> Double {
        guard x > 0 else { return 0 }
        guard x < 1 else { return 1 }
        let x1 = 0.45, x2 = 0.15
        var low = 0.0, high = 1.0, t = x
        // Halving: always ends, also where the curve is steep.
        for _ in 0..<30 {
            let at = 3 * (1 - t) * (1 - t) * t * x1 + 3 * (1 - t) * t * t * x2 + t * t * t
            if at < x { low = t } else { high = t }
            t = (low + high) / 2
        }
        return 3 * (1 - t) * t * t + t * t * t
    }
}
