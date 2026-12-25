import Foundation

/// The "Saved" row on the Account page.
enum SavedLine: Equatable, Sendable {
    /// It is being saved, or was never yet.
    case saving
    case at(Date)
    case waiting
    case elsewhere
    case tooBig
    /// The server doesn't answer as it should.
    case failed

    enum Stop: Equatable, Sendable {
        case offline, elsewhere, tooBig, failed
    }

    static func of(stop: Stop?, last: Date?) -> SavedLine {
        switch stop {
        case .offline: .waiting
        case .elsewhere: .elsewhere
        case .tooBig: .tooBig
        case .failed: .failed
        case nil: last.map(SavedLine.at) ?? .saving
        }
    }

    /// Seconds until the next try after the server failed `times` in a row.
    static func pause(after times: Int) -> Int { [30, 120, 600][min(max(times, 1), 3) - 1] }
}
