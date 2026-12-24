import Foundation

/// Names made comparable: small Latin letters without accents, no signs, Cyrillic written in Latin.
enum ImportText {
    private static let cyrillic: [Unicode.Scalar: String] = [
        "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "ѓ": "gj", "е": "e", "ж": "z", "з": "z", "ѕ": "dz",
        "и": "i", "ј": "j", "к": "k", "л": "l", "љ": "lj", "м": "m", "н": "n", "њ": "nj", "о": "o", "п": "p",
        "р": "r", "с": "s", "т": "t", "ќ": "kj", "у": "u", "ф": "f", "х": "h", "ц": "c", "ч": "c", "џ": "dz",
        "ш": "s", "щ": "st", "ъ": "a", "ы": "y", "ь": "", "э": "e", "ю": "ju", "я": "ja", "ё": "e", "й": "j",
        "і": "i", "ї": "i", "є": "e", "ґ": "g", "ђ": "dj", "ћ": "c",
    ]
    private static let special: [Unicode.Scalar: String] = [
        "ß": "ss", "ø": "o", "đ": "d", "ł": "l", "æ": "ae", "œ": "oe", "ð": "d", "þ": "th", "ı": "i",
        "&": " and ", "+": " and ", "$": "s",
    ]
    private static let dropped: Set<Unicode.Scalar> = ["'", "’", "`", "´"]

    /// "Beyoncé & JAY-Z" -> "beyonce jay z"; "and" doesn't count.
    static func fold(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.lowercased().precomposedStringWithCompatibilityMapping.unicodeScalars {
            if scalar.isASCII, isWordASCII(scalar) {
                out.append(scalar)
            } else if let latin = cyrillic[scalar] ?? special[scalar] {
                out.append(contentsOf: latin.unicodeScalars)
            } else if scalar.isASCII || scalar.value >= 0x1100 {
                append(scalar, to: &out)
            } else {
                for part in String(scalar).decomposedStringWithCanonicalMapping.unicodeScalars
                where part.properties.canonicalCombiningClass == .notReordered {
                    if let latin = cyrillic[part] {
                        out.append(contentsOf: latin.unicodeScalars)
                    } else {
                        append(part, to: &out)
                    }
                }
            }
        }
        let words = String(out).split(separator: " ")
        let named = words.filter { $0 != "and" }
        return (named.isEmpty ? words : named).joined(separator: " ")
    }

    private static func isWordASCII(_ scalar: Unicode.Scalar) -> Bool {
        (97...122).contains(scalar.value) || (48...57).contains(scalar.value)
    }

    private static func append(_ scalar: Unicode.Scalar, to out: inout String.UnicodeScalarView) {
        if dropped.contains(scalar) { return }
        let isWord = scalar.isASCII ? isWordASCII(scalar)
            : scalar.properties.isAlphabetic || scalar.properties.numericType != nil
        out.append(isWord ? scalar : " ")
    }

    private static let spellings = [("dzh", "dz"), ("sh", "s"), ("ch", "c"), ("zh", "z"), ("kj", "k"), ("gj", "g"),
                                    ("dj", "d"), ("y", "j"), ("x", "ks"), ("w", "v")]

    /// Different ways to write the same sounds in Latin ("Sashka", "Saška") become one.
    static func squash(_ folded: String) -> String {
        var text = folded.replacingOccurrences(of: " ", with: "")
        for (from, to) in spellings where text.contains(from) { text = text.replacingOccurrences(of: from, with: to) }
        return text
    }

    static func isSame(_ a: String, _ b: String) -> Bool {
        a == b || squash(a) == squash(b)
    }

    /// One letter off for every six. Short names have to be equal.
    static func isClose(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let x = Array(a.unicodeScalars), y = Array(b.unicodeScalars)
        guard abs(x.count - y.count) <= x.count / 6 + 1, min(x.count, y.count) >= 5 else { return false }
        var row = Array(0...y.count)
        for i in 1...x.count {
            var next = [i]
            next.reserveCapacity(row.count)
            for j in 1...y.count {
                next.append(min(row[j] + 1, next[j - 1] + 1, row[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1)))
            }
            row = next
        }
        return row[y.count] <= max(1, max(x.count, y.count) / 6)
    }
}
