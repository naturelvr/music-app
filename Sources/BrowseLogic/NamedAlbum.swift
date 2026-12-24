import Foundation

/// An album that is only known by name (statistics of an imported history, 0.51.0), among what a search found.
enum NamedAlbum {
    /// The one of that name by the artist, or a collection; an album before the single of the same name. Nil: none fits.
    static func pick(_ title: String, by artist: String, from found: [SearchAlbum]) -> SearchAlbum? {
        let theirs = found.filter { SameSong.artistKey($0.artist) == SameSong.artistKey(artist) }
            + found.filter { SameSong.artistKey($0.artist) == "various artists" }
        let ranked = theirs.filter { $0.release.kind != .single } + theirs.filter { $0.release.kind == .single }
        return ranked.first { name($0.release.title) == name(title) }
            ?? ranked.first { edition($0.release.title) == edition(title) }
    }

    private struct Edition: Equatable {
        var name: String
        var kinds: Set<String>
    }

    private static let kinds = [
        "live": "live", "unplugged": "live", "acoustic": "live", "remix": "remix", "remixes": "remix", "remixed": "remix",
        "instrumental": "instrumental", "instrumentals": "instrumental", "demo": "demo", "demos": "demo",
    ]

    /// "Dreamland (+ Bonus Levels)" is "Dreamland"; live and remix albums stay apart, however that is written.
    private static func edition(_ title: String) -> Edition {
        let short = title.replacingOccurrences(of: #"(?:\s*[(\[][^()\[\]]*[)\]])+\s*$"#, with: "", options: .regularExpression)
        let words = title.lowercased().split { !$0.isLetter }.map(String.init)
        return Edition(name: name(short.isEmpty ? title : short), kinds: Set(words.compactMap { kinds[$0] }))
    }

    private static func name(_ title: String) -> String { SameSong.albumKey(title, artist: "") }
}
