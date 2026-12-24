import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Better Lyrics' files (0.48.0): TTML, one `p` per line, one `span` with a time per word or syllable.
/// Spaces between the spans separate words. Background vocals are a span of their own inside the line:
/// ```
/// <p begin="2:19.610" end="2:23.809"><span begin="2:19.610" end="2:19.899">I'm</span> <span …>here</span>
///   <span ttm:role="x-bg"><span begin="2:21.720" end="2:22.154">(still</span> …</span></p>
/// ```
/// A file with line timing has the text right in the `p`.
enum LyricsTTML {
    struct File: Equatable, Sendable {
        let lines: [LyricLine]
        /// The recording's length, as the file says.
        let seconds: Double?
    }

    /// Nil when it can't be read or has no line with a time.
    static func read(_ text: String) -> File? {
        let reader = Reader()
        let parser = XMLParser(data: Data(text.utf8))
        parser.delegate = reader
        guard parser.parse() else { return nil }
        // Two singers' lines may stand in any order; background vocals stay behind their line.
        let lines = reader.rows.enumerated()
            .sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
            .flatMap(\.element.lines)
        guard !lines.isEmpty else { return nil }
        return File(lines: LyricsParsing.markBackground(lines), seconds: reader.seconds)
    }

    /// "27.395", "2:19.610", "1:02:19.610", "27.395s".
    static func seconds(_ time: String) -> Double? {
        let parts = (time.hasSuffix("s") ? String(time.dropLast()) : time)
            .split(separator: ":", omittingEmptySubsequences: false).map { Double($0) }
        guard (1...3).contains(parts.count) else { return nil }
        var total = 0.0
        for part in parts {
            guard let part, part >= 0, part.isFinite else { return nil }
            total = total * 60 + part
        }
        return total
    }

    private final class Reader: NSObject, XMLParserDelegate {
        struct Row {
            let start: Double
            let lines: [LyricLine]
        }

        private struct Piece {
            var text = ""
            let start: Double
            let end: Double?
            var isWordEnd = false
        }

        private struct Part {
            var pieces: [Piece] = []
            /// What stands outside the timed spans.
            var text = ""
        }

        private enum Span { case piece, background, skipped, plain }

        private(set) var rows: [Row] = []
        private(set) var seconds: Double?

        private var isInLine = false
        private var start: Double?
        private var end: Double?
        private var main = Part()
        private var background = Part()
        private var open: [Span] = []

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes: [String: String] = [:]) {
            let begin = attributes["begin"].flatMap(LyricsTTML.seconds)
            let end = attributes["end"].flatMap(LyricsTTML.seconds)
            switch Self.name(elementName) {
            case "body":
                seconds = attributes["dur"].flatMap(LyricsTTML.seconds)
            case "p":
                isInLine = true
                (start, self.end) = (begin, end)
                (main, background, open) = (Part(), Part(), [])
            case "span" where isInLine:
                let role = attributes["ttm:role"] ?? ""
                if role == "x-bg" {
                    open.append(.background)
                } else if role.hasPrefix("x-") {
                    // Translations and the like.
                    open.append(.skipped)
                } else if let begin {
                    open.append(.piece)
                    change { $0.pieces.append(Piece(start: begin, end: end)) }
                } else {
                    open.append(.plain)
                }
            case "br" where isInLine:
                space()
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard isInLine, !open.contains(.skipped) else { return }
            if open.last == .piece {
                change { $0.pieces[$0.pieces.count - 1].text += string }
                return
            }
            if string.contains(where: \.isWhitespace) { space() }
            change { $0.text += string }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?) {
            guard isInLine else { return }
            switch Self.name(elementName) {
            case "span": _ = open.popLast()
            case "p": finish()
            default: break
            }
        }

        private static func name(_ element: String) -> Substring { element.split(separator: ":").last ?? "" }

        private func change(_ edit: (inout Part) -> Void) {
            if open.contains(.background) { edit(&background) } else { edit(&main) }
        }

        private func space() {
            change { part in
                if !part.pieces.isEmpty { part.pieces[part.pieces.count - 1].isWordEnd = true }
                part.text += " "
            }
        }

        private func finish() {
            isInLine = false
            let mainLine = line(main, isBackground: false)
            let under = line(background, isBackground: true)
            let lines = [mainLine, under].compactMap(\.self)
            if let first = lines.first { rows.append(Row(start: first.start, lines: lines)) }
        }

        private func line(_ part: Part, isBackground: Bool) -> LyricLine? {
            var words: [LyricWord] = []
            for (index, piece) in part.pieces.enumerated() {
                let text = piece.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                let nextStartsWord = index + 1 < part.pieces.count && part.pieces[index + 1].text.first?.isWhitespace == true
                words.append(LyricWord(text: text, start: piece.start, spaceAfter:
                    piece.isWordEnd || piece.text.last?.isWhitespace == true || nextStartsWord))
            }
            if isBackground { words = LyricsParsing.unbracket(words) }
            var text = words.isEmpty ? part.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                : LyricsParsing.text(words)
            if isBackground, words.isEmpty { text = text.trimmingCharacters(in: CharacterSet(charactersIn: "()")) }
            guard !text.isEmpty, let start = words.first?.start ?? self.start else { return nil }
            // The line's own end is that of its background vocals, when it has some.
            let sungEnd = part.pieces.last?.end
            let end = (isBackground || !background.pieces.isEmpty ? sungEnd : nil) ?? self.end ?? sungEnd
            return LyricLine(text: text, start: start, end: max(start, end ?? start + LyricsTiming.lastLineLength),
                             words: words, isBackground: isBackground)
        }
    }
}
