import Foundation

/// Stops trying the direct way for a while when it keeps failing, so songs don't pay for a request
/// that YouTube refuses. Only a direct link that really played clears the count: an answer whose
/// link is then refused is a failure too.
struct DirectLinkGate: Equatable, Sendable {
    static let failuresBeforePause = 3
    static let pause: TimeInterval = 10 * 60

    private(set) var failures = 0
    private(set) var pausedUntil: Date?

    func isOpen(at now: Date) -> Bool {
        pausedUntil.map { now >= $0 } ?? true
    }

    mutating func failed(at now: Date) {
        failures += 1
        guard failures >= Self.failuresBeforePause else { return }
        failures = 0
        pausedUntil = now.addingTimeInterval(Self.pause)
    }

    mutating func played() {
        failures = 0
        pausedUntil = nil
    }
}
