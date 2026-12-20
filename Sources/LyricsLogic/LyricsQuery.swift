import Foundation

/// What we ask LRCLIB for, from YouTube's title and artist, and which result we take.
enum LyricsQuery {
    /// Bracketed parts dropped from titles when they hold one of these words
    /// ("(Official Video)", "[Lyrics]", "(feat. X)", "(Remastered 2011)").
    static let noiseWords = ["official", "video", "audio", "lyric", "lyrics", "visualizer", "visualiser",
                             "music video", "mv", "hd", "4k", "remaster", "remastered", "feat", "ft",
                             "with", "prod", "explicit", "clean"]

    /// Title without the bracketed noise, a trailing "feat. …", or an "Artist - " prefix.
    static func cleanTitle(_ title: String, artist: String) -> String {
        var out = title
        // Bracketed parts that are noise.
        for (open, close) in [("(", ")"), ("[", "]"), ("【", "】")] {
            while let range = noiseRange(in: out, open: open, close: close) { out.removeSubrange(range) }
        }
        // "feat. X" / "ft. X" without brackets.
        if let range = out.range(of: #"\s+(feat\.?|ft\.?|featuring)\s+.*$"#, options: [.regularExpression, .caseInsensitive]) {
            out.removeSubrange(range)
        }
        // "Artist - Title" (music videos).
        let first = primaryArtist(artist)
        for dash in [" - ", " – ", " — "] {
            if let range = out.range(of: dash) {
                let left = out[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
                let same = left.caseInsensitiveCompare(first) == .orderedSame
                let contains = first.count >= 3 && left.lowercased().contains(first.lowercased())
                if !first.isEmpty, same || contains {
                    out = String(out[range.upperBound...])
                }
                break
            }
        }
        return out.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    private static func noiseRange(in text: String, open: String, close: String) -> Range<String.Index>? {
        var search = text.startIndex..<text.endIndex
        while let o = text.range(of: open, range: search), let c = text.range(of: close, range: o.upperBound..<text.endIndex) {
            let inner = text[o.upperBound..<c.lowerBound].lowercased()
            let words = inner.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            let isNoise = noiseWords.contains { noise in
                noise.contains(" ") ? inner.contains(noise) : words.contains(noise)
            }
            if isNoise {
                var lower = o.lowerBound
                while lower > text.startIndex, text[text.index(before: lower)] == " " { lower = text.index(before: lower) }
                return lower..<c.upperBound
            }
            search = c.upperBound..<text.endIndex
        }
        return nil
    }

    /// First artist of "A, B & C" / "A feat. B" / "A x B"; YouTube's " - Topic" dropped.
    static func primaryArtist(_ artist: String) -> String {
        var out = artist
        if out.hasSuffix(" - Topic") { out = String(out.dropLast(8)) }
        for separator in [", ", " & ", " feat. ", " ft. ", " x ", " X ", " and ", " • "] {
            if let range = out.range(of: separator) { out = String(out[..<range.lowerBound]) }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// Which lyrics to show from an LRCLIB record: word sync, then line sync, then plain. Nil
    /// for instrumentals and empty records. `youtubePlain` (if any) wins over LRCLIB plain.
    static func choose(lyricsfile: String?, synced: String?, plain: String?, instrumental: Bool,
                       youtubePlain: String?) -> Lyrics? {
        if !instrumental {
            if let lyricsfile, let lines = LyricsParsing.lyricsfile(lyricsfile),
               !lines.isEmpty, lines.allSatisfy({ !$0.words.isEmpty }) {
                return Lyrics(sync: .word, source: .lrclibWord, lines: LyricsParsing.markBackground(lines))
            }
            if let synced {
                let lines = LyricsParsing.lrc(synced)
                if !lines.isEmpty { return Lyrics(sync: .line, source: .lrclibLine, lines: LyricsParsing.markBackground(lines)) }
            }
        }
        if let youtubePlain {
            let lines = LyricsParsing.plain(youtubePlain)
            if !lines.isEmpty { return Lyrics(sync: .plain, source: .youtube, lines: lines) }
        }
        if !instrumental, let plain {
            let lines = LyricsParsing.plain(plain)
            if !lines.isEmpty { return Lyrics(sync: .plain, source: .lrclibPlain, lines: lines) }
        }
        return nil
    }
}
