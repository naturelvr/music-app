import Foundation

/// Which songs on screen get their link before they are tapped (0.33.0), and how many requests
/// that may cost: too many could make YouTube ask whether this is a bot.
enum LinksAheadRules {
    static let songs = 5
    /// The list counts as still after this many seconds.
    static let stillFor: Double = 0.4
    /// A finger down this long without moving is a likely tap, not the start of a scroll.
    static let touchFor: Double = 0.05

    struct Row: Equatable, Sendable {
        let videoID: String
        let y: Double
        /// Higher: moved more recently, so it belongs to the page in front.
        let moved: Int
    }

    /// The first songs without a link: the page in front first, from top to bottom.
    static func pick(_ rows: [Row], needsLink: (String) -> Bool) -> [String] {
        var picked: [String] = []
        for row in rows.sorted(by: { ($1.moved, $0.y) < ($0.moved, $1.y) }) {
            guard picked.count < songs else { break }
            if !picked.contains(row.videoID), needsLink(row.videoID) { picked.append(row.videoID) }
        }
        return picked
    }
}

/// Counts the requests for links ahead and stops them after a bot check.
struct LinksAheadAllowance: Equatable, Sendable {
    static let window: TimeInterval = 10 * 60
    static let onScreen = 40
    /// Touched songs may go on a little longer: they are about to be played.
    static let touched = 60
    static let stopFor: TimeInterval = 60 * 60

    private(set) var used: [Date] = []
    private(set) var stoppedUntil: Date?

    func isStopped(at now: Date) -> Bool { stoppedUntil.map { now < $0 } ?? false }

    /// True if one more request may go out; it is then counted.
    mutating func take(at now: Date, touched: Bool) -> Bool {
        used.removeAll { now.timeIntervalSince($0) >= Self.window }
        guard !isStopped(at: now), used.count < (touched ? Self.touched : Self.onScreen) else { return false }
        used.append(now)
        return true
    }

    mutating func botCheck(at now: Date) { stoppedUntil = now.addingTimeInterval(Self.stopFor) }
}
