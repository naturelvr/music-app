/// A song name that is too long for its place runs past it (0.39.0, approved in `covers-and-names-demo.html`):
/// it waits, moves left until its copy stands where it began, and waits again. Points and seconds.
/// Pure; tested on Ubuntu.
enum NameScroll {
    static let wait: Double = 2.5
    static let speed: Double = 32
    /// Between the name and its copy.
    static let gap: Double = 44
    /// The soft edges.
    static let leftEdge: Double = 14
    static let rightEdge: Double = 22

    static func isLong(_ length: Double, room: Double) -> Bool { room > 0 && length > room + 1 }

    /// One run, from the name to its copy.
    static func duration(_ length: Double) -> Double { (length + gap) / speed }

    /// How far the name has moved. `ease`: 0...1 to 0...1.
    static func shift(after seconds: Double, length: Double, ease: (Double) -> Double) -> Double {
        (length + gap) * ease(min(max(seconds / duration(length), 0), 1))
    }

    /// The left edge is hard while the name stands at its beginning, and again before the copy gets there.
    static func leftEdge(shift: Double, length: Double) -> Double {
        max(0, min(leftEdge, shift, length + leftEdge - shift))
    }
}
