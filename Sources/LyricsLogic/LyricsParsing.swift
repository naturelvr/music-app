import Foundation

/// LRC (line-synced) and LRCLIB's Lyricsfile (word-synced YAML) readers, and plain text.
enum LyricsParsing {
    /// Bump whenever parsing or `Lyrics` changes: the cache keeps parsed lyrics in a folder named
    /// with it, so old results are never shown (0.17.3; 0.17.1's cache hid 0.17.2's bracket split).
    static let version = 4

    // MARK: LRC

    /// `[mm:ss.xx]text` lines; several stamps on one line repeat it; metadata tags (`[ar:...]`)
    /// are skipped. An empty timed line ends the line before it (an instrumental gap).
    static func lrc(_ text: String) -> [LyricLine] {
        var timed: [(start: Double, text: String)] = []
        for raw in text.components(separatedBy: .newlines) {
            var rest = Substring(raw.trimmingCharacters(in: .whitespaces))
            var stamps: [Double] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                guard let seconds = timestamp(tag) else { break }
                stamps.append(seconds)
                rest = rest[rest.index(after: close)...]
            }
            guard !stamps.isEmpty else { continue }
            let line = rest.trimmingCharacters(in: .whitespaces)
            for stamp in stamps { timed.append((stamp, line)) }
        }
        timed.sort { $0.start < $1.start }
        var lines: [LyricLine] = []
        for (index, entry) in timed.enumerated() where !entry.text.isEmpty {
            let next = timed.dropFirst(index + 1).first?.start
            lines.append(LyricLine(text: entry.text, start: entry.start,
                                   end: next ?? entry.start + LyricsTiming.lastLineLength, words: []))
        }
        return lines
    }

    /// "mm:ss", "mm:ss.x", "mm:ss.xx", "mm:ss.xxx" (also "mm:ss:xx"); nil for anything else.
    static func timestamp(_ tag: Substring) -> Double? {
        let parts = tag.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3, let minutes = Int(parts[0]), minutes >= 0 else { return nil }
        if parts.count == 3 {
            guard let seconds = Int(parts[1]), let fraction = Double("0." + parts[2]) else { return nil }
            return Double(minutes) * 60 + Double(seconds) + fraction
        }
        guard let seconds = Double(parts[1]), seconds >= 0, seconds < 60,
              parts[1].first?.isNumber == true else { return nil }
        return Double(minutes) * 60 + seconds
    }

    // MARK: Lyricsfile (LRCLIB `lyricsfile`, YAML)

    /// The subset LRCLIB writes (checked against a real record, 20 Dec 2026):
    /// ```
    /// lines:
    /// - text: ...
    ///   start_ms: 1240
    ///   end_ms: 5767
    ///   words:
    ///   - text: ...
    ///     start_ms: 1240
    /// ```
    /// Returns nil when there is no `lines:` list or a line has no start. Lines without words are
    /// kept (their `words` stay empty).
    static func lyricsfile(_ yaml: String) -> [LyricLine]? {
        struct Draft { var text = ""; var start: Double?; var end: Double?; var words: [LyricWord] = [] }
        var drafts: [Draft] = []
        var inLines = false
        var lineIndent: Int?
        var wordIndent: Int?
        var inWords = false
        var wordText: String?
        var wordStart: Double?

        func flushWord() {
            if let text = wordText, let start = wordStart, !drafts.isEmpty {
                let shown = text.trimmingCharacters(in: .whitespaces)
                if !shown.isEmpty {
                    drafts[drafts.count - 1].words.append(
                        LyricWord(text: shown, start: start, spaceAfter: text.hasSuffix(" ")))
                }
            }
            wordText = nil
            wordStart = nil
        }

        for raw in yaml.components(separatedBy: .newlines) {
            let indent = raw.prefix { $0 == " " }.count
            var body = raw.trimmingCharacters(in: .whitespaces)
            if body.isEmpty || body.hasPrefix("#") { continue }
            if !inLines {
                if indent == 0 && body == "lines:" { inLines = true }
                continue
            }
            // Another top-level key ends the list.
            if indent == 0 && !body.hasPrefix("- ") && body != "-" { break }

            let isItem = body.hasPrefix("- ")
            if isItem { body = String(body.dropFirst(2)) }

            if isItem && (lineIndent == nil || indent == lineIndent) {
                flushWord()
                lineIndent = indent
                drafts.append(Draft())
                inWords = false
                wordIndent = nil
            } else if isItem && inWords {
                flushWord()
                wordIndent = indent
            }

            guard let (key, value) = keyValue(body) else { continue }
            let inWord = inWords && wordIndent != nil && (isItem ? indent == wordIndent : indent > wordIndent!)
            if inWord {
                switch key {
                case "text": wordText = unquote(value)
                case "start_ms": wordStart = Double(value).map { $0 / 1000 }
                default: break
                }
            } else if !drafts.isEmpty {
                switch key {
                case "text": drafts[drafts.count - 1].text = unquote(value)
                case "start_ms": drafts[drafts.count - 1].start = Double(value).map { $0 / 1000 }
                case "end_ms": drafts[drafts.count - 1].end = Double(value).map { $0 / 1000 }
                case "words": flushWord(); inWords = true; wordIndent = nil
                default: break
                }
            }
        }
        flushWord()

        guard inLines, !drafts.isEmpty else { return nil }
        var lines: [LyricLine] = []
        for (index, draft) in drafts.enumerated() {
            guard let start = draft.start else { return nil }
            let text = draft.text.trimmingCharacters(in: .whitespaces)
            if text.isEmpty { continue }
            let next = drafts.dropFirst(index + 1).first?.start
            let end = draft.end ?? next ?? start + LyricsTiming.lastLineLength
            lines.append(LyricLine(text: text, start: start, end: end, words: draft.words.sorted { $0.start < $1.start }))
        }
        return lines
    }

    /// "key: value" (value may be empty).
    private static func keyValue(_ body: String) -> (String, String)? {
        guard let colon = body.firstIndex(of: ":") else { return nil }
        let key = body[..<colon].trimmingCharacters(in: .whitespaces)
        let value = body[body.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty, !key.contains(" ") else { return nil }
        return (key, value)
    }

    /// YAML scalars: 'single' ('' = '), "double" (\" \\ \n \t \uXXXX), or plain.
    static func unquote(_ value: String) -> String {
        if value.count >= 2, value.hasPrefix("'"), value.hasSuffix("'") {
            return String(value.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
            var out = ""
            let chars = Array(value.dropFirst().dropLast())
            var i = 0
            while i < chars.count {
                let c = chars[i]
                if c == "\\", i + 1 < chars.count {
                    let n = chars[i + 1]
                    switch n {
                    case "n": out.append("\n"); i += 2
                    case "t": out.append("\t"); i += 2
                    case "u" where i + 5 < chars.count:
                        let hex = String(chars[(i + 2)...(i + 5)])
                        if let code = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(code) {
                            out.unicodeScalars.append(scalar)
                        }
                        i += 6
                    default: out.append(n); i += 2
                    }
                } else {
                    out.append(c); i += 1
                }
            }
            return out
        }
        return value
    }

    // MARK: Background vocals

    /// Background vocals, which LRCLIB writes in brackets (0.17.2):
    /// - a line wholly in brackets, "(Do I wanna know?)", becomes background vocals of the line
    ///   before it (the first line never does: nothing to sit under);
    /// - brackets at the end or the start of a line, "…when you cry (when you cry)", are split off
    ///   into a background line right after it, with their own word times when the line has them.
    /// Brackets are taken off the text and off the first and last pieces.
    static func markBackground(_ lines: [LyricLine]) -> [LyricLine] {
        var out: [LyricLine] = []
        for (index, line) in lines.enumerated() {
            if index > 0, let whole = wholeBackground(line) {
                out.append(whole)
            } else {
                out.append(contentsOf: splitBackground(line))
            }
        }
        return out
    }

    private static func wholeBackground(_ line: LyricLine) -> LyricLine? {
        let text = line.text.trimmingCharacters(in: .whitespaces)
        let inner = text.dropFirst().dropLast()
        guard text.count > 2, text.hasPrefix("("), text.hasSuffix(")"),
              !inner.contains("("), !inner.contains(")") else { return nil }
        return LyricLine(text: inner.trimmingCharacters(in: .whitespaces), start: line.start, end: line.end,
                         words: unbracket(line.words), isBackground: true)
    }

    /// [main, background] when the line starts or ends with a bracketed part; otherwise [line].
    static func splitBackground(_ line: LyricLine) -> [LyricLine] {
        let text = line.text.trimmingCharacters(in: .whitespaces)
        guard let parts = bracketParts(text) else { return [line] }
        if line.words.isEmpty {
            return [LyricLine(text: parts.main, start: line.start, end: line.end, words: []),
                    LyricLine(text: parts.background, start: line.start, end: line.end, words: [], isBackground: true)]
        }
        guard let words = splitWords(line.words, trailing: parts.trailing),
              let mainFirst = words.main.first, let backFirst = words.background.first else { return [line] }
        if parts.trailing {
            let mainEnd = min(line.end, max(backFirst.start, words.main.last?.start ?? mainFirst.start))
            return [LyricLine(text: parts.main, start: line.start, end: mainEnd, words: words.main),
                    LyricLine(text: parts.background, start: backFirst.start, end: line.end,
                              words: words.background, isBackground: true)]
        }
        return [LyricLine(text: parts.main, start: mainFirst.start, end: line.end, words: words.main),
                LyricLine(text: parts.background, start: line.start, end: max(line.start, mainFirst.start),
                          words: words.background, isBackground: true)]
    }

    /// "main (back)" or "(back) main", with one bracketed part and none inside the rest.
    static func bracketParts(_ text: String) -> (main: String, background: String, trailing: Bool)? {
        func clean(_ part: Substring) -> String { part.trimmingCharacters(in: .whitespaces) }
        if text.hasSuffix(")"), let open = text.lastIndex(of: "(") {
            let main = clean(text[..<open])
            let back = clean(text[text.index(after: open)..<text.index(before: text.endIndex)])
            if !main.isEmpty, !back.isEmpty, !main.contains("("), !main.contains(")"), !back.contains(")") {
                return (main, back, true)
            }
        }
        if text.hasPrefix("("), let close = text.firstIndex(of: ")") {
            let back = clean(text[text.index(after: text.startIndex)..<close])
            let main = clean(text[text.index(after: close)...])
            if !main.isEmpty, !back.isEmpty, !main.contains("("), !main.contains(")"), !back.contains("(") {
                return (main, back, false)
            }
        }
        return nil
    }

    /// The pieces before and inside the brackets. A piece with the bracket inside it ("cry(when")
    /// is cut in two, both halves at its time.
    private static func splitWords(_ words: [LyricWord], trailing: Bool) -> (main: [LyricWord], background: [LyricWord])? {
        if trailing {
            guard let k = words.lastIndex(where: { $0.text.contains("(") }),
                  let cut = words[k].text.firstIndex(of: "(") else { return nil }
            let piece = words[k]
            var main = Array(words[..<k])
            let before = String(piece.text[..<cut])
            if !before.isEmpty { main.append(LyricWord(text: before, start: piece.start, spaceAfter: true)) }
            var back = [LyricWord(text: String(piece.text[cut...]), start: piece.start, spaceAfter: piece.spaceAfter)]
            back.append(contentsOf: words[(k + 1)...])
            return (main, unbracket(back))
        }
        guard let k = words.firstIndex(where: { $0.text.contains(")") }),
              let cut = words[k].text.firstIndex(of: ")") else { return nil }
        let piece = words[k]
        var back = Array(words[..<k])
        back.append(LyricWord(text: String(piece.text[...cut]), start: piece.start, spaceAfter: true))
        var main: [LyricWord] = []
        let after = String(piece.text[piece.text.index(after: cut)...])
        if !after.isEmpty { main.append(LyricWord(text: after, start: piece.start, spaceAfter: piece.spaceAfter)) }
        main.append(contentsOf: words[(k + 1)...])
        return (main, unbracket(back))
    }

    /// Brackets off the first and last pieces; empty pieces dropped.
    static func unbracket(_ words: [LyricWord]) -> [LyricWord] {
        var words = words
        if let first = words.first {
            words[0] = LyricWord(text: String(first.text.drop { $0 == "(" }), start: first.start,
                                 spaceAfter: first.spaceAfter)
        }
        if let last = words.last {
            words[words.count - 1] = LyricWord(text: String(last.text.reversed().drop { $0 == ")" }.reversed()),
                                               start: last.start, spaceAfter: last.spaceAfter)
        }
        return words.filter { !$0.text.isEmpty }
    }

    /// The line the pieces make.
    static func text(_ words: [LyricWord]) -> String {
        words.map { $0.text + ($0.spaceAfter ? " " : "") }.joined().trimmingCharacters(in: .whitespaces)
    }

    // MARK: Plain text

    /// Plain lyrics: one line per non-empty line, no timing (start 0).
    static func plain(_ text: String) -> [LyricLine] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { LyricLine(text: $0, start: 0, end: 0, words: []) }
    }
}
