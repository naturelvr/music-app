import Foundation

/// A song's title and artists taken apart, so that two services' names can be compared: the title itself,
/// guests, versions ("live", "remix"), and words that don't matter ("Remastered 2011", "Official Video").
struct ImportName: Sendable {
    let title: String
    /// The title without brackets and additions, folded.
    private(set) var core = ""
    /// Additions that are neither a version nor unimportant ("Part 2", "Ноќна").
    private(set) var additions: [String] = []
    private(set) var versions: Set<String> = []
    private(set) var artists: [String] = []
    /// All artists as one name ("Earth, Wind & Fire").
    private(set) var wholeArtist = ""
    /// Versions only the album speaks of ("MTV Unplugged").
    private(set) var albumVersions: Set<String> = []

    /// The title and its additions: each can be the other service's title.
    var parts: [String] { ([core] + additions).filter { !$0.isEmpty } }

    /// Words that make it another recording.
    private static let strong: [String: String] = [
        "rerecorded": "re-recorded", "recorded": "re-recorded", "taylors": "re-recorded",
        "live": "live", "concert": "live", "rehearsal": "live", "uzivo": "live", "vivo": "live", "directo": "live",
        "acoustic": "acoustic", "unplugged": "acoustic",
        "remix": "remix", "rmx": "remix", "rework": "remix", "bootleg": "remix", "mashup": "remix",
        "instrumental": "instrumental", "karaoke": "karaoke", "cover": "cover", "tribute": "cover", "demo": "demo",
        "sped": "sped up", "nightcore": "sped up", "slowed": "slowed", "reverb": "slowed",
        "orchestral": "orchestral", "orchestra": "orchestral", "symphonic": "orchestral", "piano": "piano",
        "cappella": "a cappella", "acapella": "a cappella", "8d": "8d", "session": "session", "sessions": "session",
    ]
    private static let albumStrong: Set<String> = ["live", "acoustic", "karaoke", "cover", "instrumental"]
    /// Words that change nothing.
    private static let weak: Set<String> = [
        "edit", "radio", "extended", "mix", "version", "single", "album", "original", "remaster", "remastered",
        "remasterd", "mono", "stereo", "deluxe", "bonus", "track", "explicit", "clean", "official", "video", "audio",
        "lyrics", "lyric", "visualizer", "visualiser", "music", "hd", "hq", "4k", "edition", "master", "anniversary",
        "digital", "new", "full", "song", "from", "the", "soundtrack", "motion", "picture", "ost", "clip", "mv", "m", "v",
    ]
    private static let guestWords: Set<String> = ["feat", "ft", "featuring", "with", "prod", "w", "con"]
    private static let tributeWords: Set<String> = ["tribute", "karaoke", "cover", "covers"]

    init(title: String, artist: String, album: String? = nil) {
        self.title = title
        let pieces = Self.pieces(of: title)
        core = ImportText.fold(pieces.core)
        var guests: [String] = []
        for extra in pieces.extras {
            let folded = ImportText.fold(extra)
            let words = folded.split(separator: " ").map(String.init)
            guard let first = words.first, let last = words.last else { continue }
            if words.count > 1, first == "from" { continue }
            if words.count > 1, Self.guestWords.contains(first) {
                guests += Self.artists(in: extra.split(separator: " ").dropFirst().joined(separator: " "))
                continue
            }
            let found = Set(words.compactMap { Self.strong[$0] })
            if !found.isEmpty {
                versions.formUnion(found)
                continue
            }
            if words.allSatisfy({ Self.weak.contains($0) || $0.allSatisfy(\.isNumber) }) { continue }
            // "2011 Mix", "Single Edit": a named mix is another recording, the rest isn't.
            if words.count <= 4, ["version", "edit", "mix", "remaster", "remastered"].contains(last) {
                if last == "mix" { versions.insert("remix") }
                continue
            }
            additions.append(folded)
        }
        if core.isEmpty, let first = additions.first { core = first }
        artists = (Self.artists(in: artist) + guests).map(Self.artistName).filter { !$0.isEmpty }
        wholeArtist = Self.artistName(artist)
        // "A Tribute to ...", "Karaoke Hits", "Made Famous By ...": somebody else sings it.
        if !Self.tributeWords.isDisjoint(with: wholeArtist.split(separator: " ").map(String.init))
            || wholeArtist.contains("made famous") || wholeArtist.contains("style of") {
            versions.insert("cover")
        }
        albumVersions = Set(ImportText.fold(album ?? "").split(separator: " ").compactMap { Self.strong[String($0)] })
            .intersection(Self.albumStrong)
    }

    func adding(versions more: Set<String>) -> ImportName {
        var name = self
        name.versions.formUnion(more)
        return name
    }

    // MARK: Taking a title apart

    private static let opening: Set<Character> = ["(", "[", "【", "（"]
    private static let closing: Set<Character> = [")", "]", "】", "）"]
    private static let dashes: Set<String> = ["-", "–", "—"]
    private static let featured: Set<String> = ["feat", "feat.", "ft", "ft.", "featuring"]

    /// "Zombie (Live) - Remastered feat. X" -> "Zombie" and its additions.
    static func pieces(of title: String) -> (core: String, extras: [String]) {
        var bracketed: [String] = []
        let open = withoutBrackets(title, removed: &bracketed)
        var groups: [[String]] = [[]]
        for word in open.split(whereSeparator: \.isWhitespace).map(String.init) {
            // A dash between two words, not at the start or the end.
            if dashes.contains(word), !(groups.count == 1 && groups[0].isEmpty) {
                groups.append([])
            } else {
                groups[groups.count - 1].append(word)
            }
        }
        var core = groups[0]
        var extras = groups.dropFirst().filter { !$0.isEmpty }.map { $0.joined(separator: " ") } + bracketed
        if let place = core.indices.dropFirst().first(where: { featured.contains(core[$0].lowercased()) }),
           place + 1 < core.count {
            extras.append("feat " + core[(place + 1)...].joined(separator: " "))
            core = Array(core[..<place])
        }
        return (core.joined(separator: " "), extras)
    }

    /// Takes out what is in brackets, inner ones first.
    static func withoutBrackets(_ title: String, removed: inout [String]) -> String {
        var text = Array(title)
        for _ in 0..<3 {
            guard text.contains(where: opening.contains) else { break }
            var out: [Character] = []
            /// Where the last open bracket stands in `out`.
            var open: Int?
            for character in text {
                if opening.contains(character) {
                    open = out.count
                    out.append(character)
                } else if closing.contains(character), let start = open {
                    removed.append(String(out[(start + 1)...]))
                    out.removeSubrange(start...)
                    out.append(" ")
                    open = nil
                } else {
                    if closing.contains(character) { open = nil }
                    out.append(character)
                }
            }
            text = out
        }
        return String(text)
    }

    private static let separators: Set<Character> = [",", "/", "•", "、", ";"]
    private static let joiners: Set<String> = [
        "&", "x", "feat", "feat.", "ft", "ft.", "featuring", "with", "presents", "and", "und", "y", "e", "и", "i", "vs", "vs.",
    ]

    /// "A, B & C feat. D" -> A, B, C, D.
    static func artists(in text: String) -> [String] {
        var names: [String] = []
        for part in text.split(whereSeparator: { separators.contains($0) }) {
            let words = part.split(whereSeparator: \.isWhitespace).map(String.init)
            var name: [String] = []
            for (index, word) in words.enumerated() {
                if index > 0, index < words.count - 1, joiners.contains(word.lowercased()) {
                    if !name.isEmpty { names.append(name.joined(separator: " ")) }
                    name = []
                } else {
                    name.append(word)
                }
            }
            if !name.isEmpty { names.append(name.joined(separator: " ")) }
        }
        return names
    }

    private static func artistName(_ text: String) -> String {
        let folded = ImportText.fold(text)
        return folded.hasPrefix("the ") && folded.count > 4 ? String(folded.dropFirst(4)) : folded
    }

    // MARK: Comparing

    enum TitleMatch: Int, Comparable, Sendable {
        case close = 1
        /// The same, but one has an addition the other hasn't.
        case sameWithAddition = 2
        case same = 3

        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    func titleMatch(_ other: ImportName) -> TitleMatch? {
        if Self.isMasked(title, other.title) { return .same }
        let mine = parts, theirs = other.parts
        if mine.contains(where: { part in theirs.contains { ImportText.isSame(part, $0) } }) {
            let extra = additions.contains { addition in !theirs.contains { ImportText.isSame(addition, $0) } }
                || other.additions.contains { addition in !mine.contains { ImportText.isSame(addition, $0) } }
            return ImportText.isSame(core, other.core) && !extra ? .same : .sameWithAddition
        }
        if ImportText.isClose(ImportText.squash(core), ImportText.squash(other.core)) { return .close }
        // One title goes on where the other ends.
        guard core.contains(" "), other.core.contains(" ") else { return nil }
        return (core + " ").hasPrefix(other.core + " ") || (other.core + " ").hasPrefix(core + " ") ? .close : nil
    }

    func hasArtist(of other: ImportName) -> Bool {
        guard !artists.isEmpty, !other.artists.isEmpty else { return false }
        if ImportText.isSame(wholeArtist, other.wholeArtist) { return true }
        return artists.contains { mine in
            other.artists.contains { theirs in
                ImportText.isSame(mine, theirs)
                    || (mine.count > 6 && ImportText.isClose(ImportText.squash(mine), ImportText.squash(theirs)))
            }
        }
    }

    private static let countWords: Set<String> = ["i", "ii", "iii", "iv", "v", "vi", "one", "two", "three"]

    /// "Part 2", "III": titles with other numbers are other songs.
    var numbers: Set<String> {
        Set((additions + [core]).joined(separator: " ").split(separator: " ").map(String.init)
            .filter { Self.countWords.contains($0) || $0.contains(where: \.isNumber) })
    }

    /// "F**k You" and "Fuck You": what stands under the stars doesn't count.
    static func isMasked(_ a: String, _ b: String) -> Bool {
        guard a.contains("*") || b.contains("*") else { return false }
        func words(_ title: String) -> [String] {
            let open = title.prefix { !opening.contains($0) }.lowercased()
            return String(open.filter { $0.isLetter || $0.isNumber || $0.isWhitespace || $0 == "*" })
                .split(whereSeparator: \.isWhitespace).map(String.init)
        }
        let x = words(a), y = words(b)
        guard !x.isEmpty, x.count == y.count else { return false }
        return zip(x, y).allSatisfy { one, two in
            let shown = [one, two].compactMap { word in word.firstIndex(of: "*").map { word.distance(from: word.startIndex, to: $0) } }
            guard let count = shown.min() else { return ImportText.fold(one) == ImportText.fold(two) }
            return count > 0 && one.prefix(count) == two.prefix(count)
        }
    }
}
