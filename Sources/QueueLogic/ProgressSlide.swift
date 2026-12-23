import Foundation

/// A finger on the player's progress bar (0.39.0), as on iOS's lock screen: the song doesn't jump to the
/// finger, sliding moves it from where it was. Pure; tested on Ubuntu.
struct ProgressSlide: Equatable {
    /// A finger that never got this far (points) only tapped.
    static let tapReach: Double = 3

    /// The song under the finger; the slide counts only for this one.
    let song: UUID?
    /// Where the song would go on, 0...1.
    private(set) var fraction: Double
    private let start: Double
    private let length: Double
    private let touch: Double
    private var farthest: Double = 0

    /// Nil while the song's length isn't known.
    /// - Parameters:
    ///   - fraction: the song's place at the touch, 0...1.
    ///   - length: the song's length in seconds.
    ///   - finger: where the finger is, in points along the bar.
    init?(song: UUID?, fraction: Double, length: Double, finger: Double) {
        guard length > 0 else { return nil }
        self.song = song
        self.fraction = min(max(fraction, 0), 1)
        start = self.fraction
        self.length = length
        touch = finger
    }

    mutating func move(to finger: Double, width: Double) {
        guard width > 0 else { return }
        farthest = max(farthest, abs(finger - touch))
        fraction = min(max(start + (finger - touch) / width, 0), 1)
    }

    /// Seconds to go to when the finger lifts; nil after a tap.
    var target: Double? { farthest >= Self.tapReach ? fraction * length : nil }
}
