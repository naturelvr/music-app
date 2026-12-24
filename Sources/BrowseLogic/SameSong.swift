import Foundation

/// The same song can be on YouTube Music more than once (album, single, clean version), each copy
/// with its own video id. The lists show one row per song (0.34.1, Nikola). Nothing is deleted.
enum SameSong {
    /// The copy to show, and every copy of the song in the list (the shown one included).
    struct Group<Item> {
        let shown: Item
        let copies: [Item]
    }

    enum Placement: Equatable {
        /// Not in the list: goes to the top.
        case top
        /// In the list already, by a copy that stays.
        case keep
        /// Takes the place of the copy at this index.
        case replace(Int)
    }

    private static let versions: Set<String> = ["live", "acoustic", "unplugged"]

    /// Equal for copies of one song: the title without guests and remaster notes, and the first
    /// artist. A song from a live or acoustic album stays apart also when its title doesn't say so.
    static func key(title: String, artist: String, album: String? = nil) -> String {
        let name = fold(HomeLayout.shortTitle(title))
        let version = words(name).isDisjoint(with: versions) ? words(fold(album ?? "")).intersection(versions).sorted() : []
        return ([name, artistKey(artist)] + version).joined(separator: "\n")
    }

    /// The first artist of "A, B & C", equal however it is written.
    static func artistKey(_ artist: String) -> String {
        fold([", ", " & ", " • "].reduce(artist) { $0.components(separatedBy: $1)[0] })
    }

    /// Equal for one album, with or without "- Single", "(Remastered)" and the like (statistics, 0.51.0).
    static func albumKey(_ album: String, artist: String) -> String { albumName(album) + "\n" + artistKey(artist) }

    /// The album has the song's own name.
    static func isNamedAfter(_ title: String, album: String) -> Bool { albumName(album) == fold(HomeLayout.shortTitle(title)) }

    private static func albumName(_ album: String) -> String {
        let name = [" - Single", " - EP"].reduce(album) { $0.hasSuffix($1) ? String($0.dropLast($1.count)) : $0 }
        return fold(HomeLayout.shortTitle(name))
    }

    /// One group per song, in the place of its first copy. Shown: the liked copy, else the first
    /// (the lists are newest first, so the one played last).
    static func groups<Item>(_ items: [Item], key: (Item) -> String, isLiked: (Item) -> Bool) -> [Group<Item>] {
        var order: [String] = []
        var copies: [String: [Item]] = [:]
        for item in items {
            let key = key(item)
            if copies[key] == nil { order.append(key) }
            copies[key, default: []].append(item)
        }
        return order.compactMap { key in
            guard let all = copies[key], let first = all.first else { return nil }
            return Group(shown: all.first(where: isLiked) ?? first, copies: all)
        }
    }

    /// Where a song played from Search goes in Recent searches: songs already there don't move.
    static func placement<Item>(of new: Item, in list: [Item], key: (Item) -> String,
                                isLiked: (Item) -> Bool) -> Placement {
        let newKey = key(new)
        guard let index = list.firstIndex(where: { key($0) == newKey }) else { return .top }
        if !isLiked(new), list.contains(where: { key($0) == newKey && isLiked($0) }) { return .keep }
        return .replace(index)
    }

    private static func fold(_ text: String) -> String {
        text.replacingOccurrences(of: "’", with: "'")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func words(_ text: String) -> Set<String> {
        Set(text.split { !$0.isLetter }.map(String.init))
    }
}
