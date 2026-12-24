import Foundation

/// Does a source's timing belong to the song that plays (0.48.0)? The sources sometimes answer with another
/// version of it, half a second or ten seconds off. LRCLIB has line-by-line entries of most songs by many
/// people; a good timing starts its lines where they do.
///
/// Measured on 24 Dec 2026 with 30 well-known songs: 27 of them have word timing that passes.
struct LyricsCheck: Sendable {
    /// How far (seconds) the line starts may typically be from other people's.
    static let farthest = 0.4
    /// How much of an entry's text has to be in the lyrics.
    static let sharedText = 0.5
    /// Fewer line starts in common than this say nothing.
    static let fewestStarts = 5
    static let mostEntries = 8

    struct Fit: Equatable, Sendable {
        let distance: Double
        let shared: Double
        var isGood: Bool { distance <= farthest && shared >= sharedText }
    }

    let song: LyricsQuery.Wanted
    /// Different people's line-by-line entries of the song.
    let entries: [[LyricLine]]

    /// `synced`: LRC texts of the song. The same entry sent in twice counts once.
    init(song: LyricsQuery.Wanted, synced: [String]) {
        self.song = song
        var seen: Set<[Int]> = []
        var entries: [[LyricLine]] = []
        for text in synced where entries.count < Self.mostEntries {
            let lines = LyricsParsing.lrc(text)
            guard !lines.isEmpty, seen.insert(lines.prefix(8).map { Int(($0.start * 10).rounded()) }).inserted else { continue }
            entries.append(lines)
        }
        self.entries = entries
    }

    /// Whether to use these lines, with a note for the debug log. Without an entry to compare with, the
    /// recording's length decides.
    func accepts(_ lines: [LyricLine], seconds: Double?) -> (isGood: Bool, note: String) {
        if let fit = fit(lines) {
            let distance = fit.distance.isFinite ? String(format: "%.2f s off", fit.distance) : "no lines in common"
            return (fit.isGood, distance + String(format: ", %.0f %% of the text", fit.shared * 100))
        }
        guard let seconds, let wanted = song.seconds else { return (false, "nothing to compare with") }
        return (abs(seconds - wanted) <= LyricsQuery.lengthTolerance, String(format: "%.1f s long", seconds))
    }

    /// The middle of what every entry says; nil without entries.
    func fit(_ lines: [LyricLine]) -> Fit? {
        guard !entries.isEmpty else { return nil }
        let own = Self.tokens(lines)
        let fits = entries.map { Self.fit(own, to: Self.tokens($0), lines: $0.count) }
        return Fit(distance: Self.median(fits.map(\.distance)), shared: Self.median(fits.map(\.shared)))
    }

    private struct Token {
        let word: String
        /// Nil for a word whose time isn't known (line timing: all but the first of the line).
        let time: Double?
        let isLineStart: Bool
    }

    private static func fit(_ own: [Token], to entry: [Token], lines: Int) -> Fit {
        // The words both have, in order.
        let change = entry.map(\.word).difference(from: own.map(\.word))
        var removed: Set<Int> = [], inserted: Set<Int> = []
        for step in change {
            switch step {
            case let .remove(offset, _, _): removed.insert(offset)
            case let .insert(offset, _, _): inserted.insert(offset)
            }
        }
        let pairs = zip(own.indices.filter { !removed.contains($0) }.map { own[$0] },
                        entry.indices.filter { !inserted.contains($0) }.map { entry[$0] })
        var distances: [Double] = []
        var count = 0
        for (mine, theirs) in pairs {
            count += 1
            if theirs.isLineStart, let a = mine.time, let b = theirs.time { distances.append(abs(a - b)) }
        }
        let isEnough = distances.count >= min(fewestStarts, max(1, lines))
        return Fit(distance: isEnough ? median(distances) : .infinity, shared: Double(count) / Double(max(1, entry.count)))
    }

    private static func tokens(_ lines: [LyricLine]) -> [Token] {
        lines.flatMap { line -> [Token] in
            let pieces = LyricsTiming.pieces(line)
            let words = pieces.groups.compactMap { group -> (word: String, time: Double?)? in
                guard let first = group.first else { return nil }
                let word = LyricsQuery.fold(group.map { pieces.texts[$0] }.joined())
                return word.isEmpty ? nil : (word, line.words.isEmpty ? nil : line.words[first].start)
            }
            return words.enumerated().map { index, word in
                Token(word: word.word, time: word.time ?? (index == 0 ? line.start : nil), isLineStart: index == 0)
            }
        }
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return .infinity }
        let middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }
}
