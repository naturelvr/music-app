import Foundation

/// The player's progress bar at a song change (0.37.1): it glides from where it was to the new song's
/// place instead of jumping. Pure; tested on Ubuntu.
struct ProgressGlide {
    /// Seconds.
    static let duration: Double = 0.45

    private var song: UUID?
    private var shown: Double?
    private var start: (from: Double, at: Double)?

    /// The fraction to draw. `now`: seconds on any clock. `ease`: 0...1 to 0...1.
    mutating func fraction(song: UUID?, live: Double, now: Double, ease: (Double) -> Double) -> Double {
        // `shown` is from the last drawing, so still the old song's.
        if let shown, song != self.song { start = (shown, now) }
        self.song = song
        var result = live
        if let glide = start {
            let progress = (now - glide.at) / Self.duration
            if progress >= 0, progress < 1 {
                result = glide.from + (live - glide.from) * ease(progress)
            } else {
                start = nil
            }
        }
        shown = result
        return result
    }
}
