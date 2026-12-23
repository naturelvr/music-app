import QuartzCore

/// Calls back once per screen frame with the seconds since the last one, until told to stop (0.46.0).
@MainActor
final class FrameClock: NSObject {
    private let framesPerSecond: Float
    /// Returns false to stop.
    private let onFrame: (Double) -> Bool
    private var link: CADisplayLink?
    private var last: CFTimeInterval?

    /// After a pause (the app was away) the time goes on from where it was.
    private static let longestStep: Double = 0.1

    init(framesPerSecond: Float, onFrame: @escaping (Double) -> Bool) {
        self.framesPerSecond = framesPerSecond
        self.onFrame = onFrame
    }

    func start() {
        guard link == nil else { return }
        // The link holds on to this object until it is stopped.
        let link = CADisplayLink(target: self, selector: #selector(frame))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(30, framesPerSecond), maximum: framesPerSecond,
                                                        preferred: framesPerSecond)
        link.add(to: .main, forMode: .common)
        self.link = link
        last = nil
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func frame(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        let step = min(max(0, now - (last ?? link.timestamp)), Self.longestStep)
        last = now
        if !onFrame(step) { stop() }
    }
}
