import Foundation

/// Lastwave Lyrics' answer (0.48.0), `GET /v1/lyrics`. Times in milliseconds.
struct LastwaveAnswer: Decodable, Sendable {
    struct Line: Decodable, Sendable {
        let start: Double
        let end: Double?
        let text: String
        let isBg: Bool?
        let words: [Word]?
    }

    struct Word: Decodable, Sendable {
        let text: String
        let start: Double
    }

    let title: String?
    let artist: String?
    let durationMs: Double?
    let lines: [Line]

    var seconds: Double? { durationMs.map { $0 / 1000 } }

    var lyricLines: [LyricLine] {
        LyricsParsing.markBackground(lines.compactMap { line in
            var words = Self.words(line)
            var text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let isBackground = line.isBg == true
            if isBackground {
                words = LyricsParsing.unbracket(words)
                text = text.trimmingCharacters(in: CharacterSet(charactersIn: "()"))
            }
            guard !text.isEmpty else { return nil }
            let start = words.first?.start ?? line.start / 1000
            return LyricLine(text: text, start: start, end: max(start, line.end.map { $0 / 1000 } ?? start + LyricsTiming.lastLineLength),
                             words: words, isBackground: isBackground)
        })
    }

    /// Some files have a space behind every word, some in front of it, some none at all. The line's text
    /// has them in the right place, so that decides.
    private static func words(_ line: Line) -> [LyricWord] {
        let pieces = (line.words ?? []).map { (raw: $0.text, text: $0.text.trimmingCharacters(in: .whitespacesAndNewlines), start: $0.start / 1000) }
            .filter { !$0.text.isEmpty }
        var rest = line.text[...]
        return pieces.enumerated().map { index, piece in
            rest = rest.drop(while: \.isWhitespace)
            let isWordEnd: Bool
            if rest.hasPrefix(piece.text) {
                rest = rest.dropFirst(piece.text.count)
                isWordEnd = rest.first?.isWhitespace ?? true
            } else {
                isWordEnd = piece.raw.last?.isWhitespace == true
                    || (index + 1 < pieces.count && pieces[index + 1].raw.first?.isWhitespace == true)
            }
            return LyricWord(text: piece.text, start: piece.start, spaceAfter: isWordEnd)
        }
    }
}
