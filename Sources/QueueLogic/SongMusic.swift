import Foundation

/// What the DJ knows about a song (0.47.0). Read once from the song's file on the phone; all times are
/// seconds into that file, in order. Pure; tested on Ubuntu.
struct SongMusic: Codable, Equatable, Sendable {
    struct Span: Codable, Equatable, Sendable {
        var from: Double
        var to: Double

        /// How long both are at once.
        func shared(with other: Span) -> Double { max(0, min(to, other.to) - max(from, other.from)) }
    }

    struct Key: Codable, Equatable, Sendable {
        var span: Span
        /// 0 = C, 1 = C sharp, up to 11 = B.
        var tonic: Int
        var isMinor: Bool

        /// Its place on the circle of fifths. A minor key stands with its relative major.
        var fifths: Int { ((isMinor ? tonic + 3 : tonic) * 7) % 12 }

        /// The same key, its relative, or a neighbour on the circle: these sound right together.
        func fits(_ other: Key) -> Bool {
            let steps = abs(fifths - other.fifths)
            return min(steps, 12 - steps) <= 1
        }
    }

    struct Level: Equatable, Sendable {
        var time: Double
        /// LUFS
        var loudness: Double
    }

    var length: Double
    var beats: [Double]
    var bars: [Double]
    var keys: [Key]
    var singing: [Span]
    /// From the first sound to where only a quiet rest is left.
    var music: Span

    /// This much below the song's own loudness, the end counts as quiet.
    static let quietEnd: Double = 15
    /// The start is only skipped while it is as good as silent: quiet intros belong to the song.
    static let silentStart: Double = 30
    /// A longer quiet ending or start is part of the song and is kept from there on.
    static let mostLeftOut: Double = 15

    /// Where the music starts and ends. Singing always belongs to it.
    static func music(levels: [Level], loudness: Double, singing: [Span], length: Double) -> Span {
        var from = levels.first { $0.loudness >= loudness - silentStart }?.time ?? 0
        var to = levels.last { $0.loudness >= loudness - quietEnd }?.time ?? length
        from = min(from, mostLeftOut)
        to = max(to, length - mostLeftOut)
        if let first = singing.first { from = min(from, first.from) }
        if let last = singing.map(\.to).max() { to = max(to, last) }
        return Span(from: max(0, from), to: min(length, to))
    }

    /// Seconds from beat to beat in this part of the song; nil: no steady beat there.
    func beat(in part: Span) -> Double? {
        let inside = beats.filter { $0 >= part.from && $0 <= part.to }
        guard inside.count >= 12 else { return nil }
        let steps = zip(inside.dropFirst(), inside).map { $0 - $1 }
        let middle = steps.sorted()[steps.count / 2]
        let steady = steps.filter { abs($0 - middle) <= middle * 0.06 }
        guard middle > 0, Double(steady.count) >= Double(steps.count) * 0.9 else { return nil }
        return steady.reduce(0, +) / Double(steady.count)
    }

    /// The key heard longest in this part of the song.
    func key(in part: Span) -> Key? {
        keys.filter { $0.span.shared(with: part) > 0 }.max { $0.span.shared(with: part) < $1.span.shared(with: part) }
    }
}
