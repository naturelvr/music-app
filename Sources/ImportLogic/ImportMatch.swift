import Foundation

/// Finds the same song on YouTube Music (0.49.0). The rules were tried on 24 playlists with 1,515 songs, hits and
/// little-known ones in several languages: a song counts as found only when title, artist, version and length
/// agree. Everything else is shown to the person, who picks.
enum ImportMatch {
    struct Query: Equatable, Sendable {
        let text: String
        let inVideos: Bool
    }

    /// Asked one after the other until a sure one is there.
    static func queries(for song: ImportSong) -> [Query] {
        let core = ImportName.pieces(of: song.title).core
        // YouTube finds nothing for "F**k".
        let readable = core.split(separator: " ").filter { !$0.contains("*") }.joined(separator: " ")
        let first = ImportName.artists(in: song.artist).first ?? ""
        let short = [readable.isEmpty ? core : readable, first].filter { !$0.isEmpty }.joined(separator: " ")
        let full = [song.title, song.artist].filter { !$0.isEmpty }.joined(separator: " ")
        var queries = [Query(text: full, inVideos: false)]
        if short != full { queries.append(Query(text: short, inVideos: false)) }
        queries.append(Query(text: short, inVideos: true))
        return queries
    }

    /// A candidate with its place: the lowest is the best.
    struct Ranked: Equatable, Sendable {
        var rank: Double
        var choice: ImportChoice
    }

    /// How well one candidate fits; nil: another song.
    struct Judge: Sendable {
        let song: ImportSong
        private let name: ImportName

        init(_ song: ImportSong) {
            self.song = song
            name = ImportName(title: song.title, artist: song.artist, album: song.album)
        }

        /// `place`: where it stood in YouTube's answer.
        func ranked(_ candidate: ImportCandidate, place: Int) -> Ranked? {
            guard let (rank, doubt) = verdict(candidate) else { return nil }
            return Ranked(rank: rank + Double(place) * 0.01, choice: ImportChoice(candidate: candidate, doubt: doubt))
        }

        private func verdict(_ candidate: ImportCandidate) -> (rank: Double, doubt: ImportDoubt?)? {
            var other = ImportName(title: candidate.title, artist: candidate.artist, album: candidate.album)
            var title = name.titleMatch(other)
            var isArtist = name.hasArtist(of: other)
            if candidate.isVideo, title == nil || !isArtist {
                if let better = readVideoTitle(candidate, versions: other.versions, than: isArtist ? title : nil) {
                    (other, title) = better
                    isArtist = true
                }
            }
            guard let title else { return nil }

            let off = candidate.seconds.flatMap { found in song.seconds.map { found - $0 } }
            let distance = off.map(abs)
            var doubt = ImportDoubt()
            if let off, abs(off) > 2 { doubt.secondsOff = Int(off.rounded()) }

            guard isArtist else {
                // The same title by somebody else: only worth showing when the length fits, too.
                guard title > .close, let distance, distance <= 8 else { return nil }
                doubt.isOtherArtist = true
                return (50 + distance, doubt)
            }

            // The version, from the titles; what only an album says counts when the length agrees with it.
            let named = name.versions.subtracting(["session"]) == other.versions.subtracting(["session"])
            var hidden: Set<String> = []
            if named {
                hidden = other.albumVersions.subtracting(name.versions).subtracting(name.albumVersions).subtracting(other.versions)
                if hidden.isEmpty, name.versions.isEmpty,
                   !name.albumVersions.subtracting(other.versions).subtracting(other.albumVersions).isEmpty {
                    hidden = name.albumVersions
                }
            }
            let isVersion = named && (hidden.isEmpty || (distance ?? .infinity) <= 1.5)

            var limit = switch title {
            case .same: 5.5
            case .sameWithAddition: 1.5
            case .close: 2.5
            }
            if title < .same, name.numbers != other.numbers { limit = -1 }
            let isNear = distance.map { $0 <= limit } ?? (title == .same && hidden.isEmpty)
            let isTrustedVideo = candidate.kind == .officialVideo && title == .same && (distance ?? .infinity) <= 2.5

            if isVersion, isNear, !candidate.isVideo || isTrustedVideo {
                if song.isExplicit == true, !candidate.isExplicit, !candidate.isVideo {
                    return (4 + (distance ?? 0) / 10, ImportDoubt(maybeClean: true))
                }
                var rank = max(0, (distance ?? 0) - 1) / 10
                if let isExplicit = song.isExplicit, isExplicit != candidate.isExplicit { rank += 1 }
                if isSameAlbum(candidate) { rank -= 0.5 }
                if candidate.isVideo { rank += 2 }
                return (rank, nil)
            }

            if candidate.isVideo { doubt.video = candidate.kind == .officialVideo ? .official : .upload }
            if !isVersion {
                let mine = name.versions.union(name.albumVersions), theirs = other.versions.union(other.albumVersions)
                if let version = theirs.subtracting(mine).min() {
                    doubt.version = version
                } else {
                    doubt.missingVersion = mine.subtracting(theirs).min()
                }
            }
            if title < .same, !isNear { doubt.isOtherTitle = true }
            if song.seconds == nil { doubt.isLengthUnknown = true }
            var rank = 5 + min(distance ?? 30, 120) / 6
            if candidate.isVideo { rank += 10 }
            if !isVersion { rank += 8 }
            if title == .close { rank += 6 } else if title == .sameWithAddition { rank += 3 }
            return (rank, doubt)
        }

        /// Uploads often have both names in the title: "Artist - Title (Official Video)".
        private func readVideoTitle(_ candidate: ImportCandidate, versions: Set<String>,
                                    than known: ImportName.TitleMatch?) -> (ImportName, ImportName.TitleMatch?)? {
            var removed: [String] = []
            let pieces = Self.split(ImportName.withoutBrackets(candidate.title, removed: &removed))
            var best: (ImportName, ImportName.TitleMatch?)?
            var level = known
            for (i, artist) in pieces.enumerated() {
                for (j, title) in pieces.enumerated() where i != j {
                    let read = ImportName(title: title, artist: artist + ", " + candidate.artist)
                    guard let match = name.titleMatch(read), name.hasArtist(of: read), level.map({ match > $0 }) ?? true else { continue }
                    best = (read.adding(versions: versions), match)
                    level = match
                }
            }
            return best
        }

        /// At " - ", " | ", ": " and before a quote.
        private static func split(_ title: String) -> [String] {
            var pieces: [[String]] = [[]]
            for word in title.split(whereSeparator: \.isWhitespace).map(String.init) {
                if ["-", "–", "—", "|"].contains(word) {
                    pieces.append([])
                } else if word.hasSuffix(":") {
                    pieces[pieces.count - 1].append(String(word.dropLast()))
                    pieces.append([])
                } else if word.hasPrefix("\"") || word.hasPrefix("“") {
                    pieces.append([word])
                } else {
                    pieces[pieces.count - 1].append(word)
                }
            }
            return pieces.filter { !$0.isEmpty }.map { $0.joined(separator: " ") }
        }

        func isSameAlbum(_ candidate: ImportCandidate) -> Bool {
            guard let mine = song.album, let theirs = candidate.album else { return false }
            let a = ImportText.fold(ImportName.pieces(of: mine).core)
            return !a.isEmpty && a == ImportText.fold(ImportName.pieces(of: theirs).core)
        }
    }

    // MARK: A music video's song (0.50.0)

    /// How a video can be meant: uploads often have both names in the title, "Artist - Title (Official Video)".
    static func readings(title: String, artist: String) -> [ImportSong] {
        var removed: [String] = []
        let plain = ImportName.withoutBrackets(title, removed: &removed).trimmingCharacters(in: .whitespaces)
        let versions = removed.filter { !ImportName(title: "a (" + $0 + ")", artist: "").versions.isEmpty }.map { " (" + $0 + ")" }.joined()
        var songs: [ImportSong] = []
        for dash in [" - ", " – ", " — ", " | "] {
            let sides = plain.components(separatedBy: dash).map { $0.trimmingCharacters(in: .whitespaces) }
            guard sides.count >= 2, !sides[0].isEmpty, !sides[1].isEmpty else { continue }
            songs.append(ImportSong(title: sides[1] + versions, artist: sides[0]))
            break
        }
        songs.append(ImportSong(title: title, artist: artist))
        return songs
    }

    /// The song itself: the same title, artist and version. A video is often longer or shorter, so the length doesn't count.
    static func isSongItself(_ choice: ImportChoice) -> Bool {
        guard !choice.candidate.isVideo else { return false }
        guard let doubt = choice.doubt else { return true }
        return doubt.version == nil && doubt.missingVersion == nil && !doubt.isOtherTitle && !doubt.isOtherArtist
    }

    static let shown = 3

    /// The choices, best first: only the best when it is sure, else up to three.
    static func choices(_ ranked: [Ranked], for song: ImportSong) -> [ImportChoice] {
        var seen: Set<String> = []
        var sorted = ranked.sorted { $0.rank < $1.rank }.filter { seen.insert($0.choice.candidate.videoID).inserted }
        if song.seconds == nil { sorted = withoutLength(sorted, song: song) }
        if let sure = sorted.first(where: { $0.choice.doubt == nil }) { return [sure.choice] }
        return sorted.prefix(shown).map(\.choice)
    }

    /// Without a length nothing tells a single from an album version. Sure only when the versions on the same
    /// album, or else all of them, are about as long as each other.
    private static func withoutLength(_ sorted: [Ranked], song: ImportSong) -> [Ranked] {
        let judge = Judge(song)
        let fitting = sorted.filter { $0.choice.doubt == nil || $0.choice.doubt == ImportDoubt(maybeClean: true) }
        let sameAlbum = fitting.filter { judge.isSameAlbum($0.choice.candidate) }
        let compared = sameAlbum.isEmpty ? fitting : sameAlbum
        let lengths = compared.compactMap(\.choice.candidate.seconds)
        if let first = compared.first, let shortest = lengths.min(), let longest = lengths.max(), longest - shortest <= 6 {
            return [first]
        }
        return sorted.map { item in
            var item = item
            if item.choice.doubt == nil { item.choice.doubt = ImportDoubt(isLengthUnknown: true) }
            return item
        }
    }
}
