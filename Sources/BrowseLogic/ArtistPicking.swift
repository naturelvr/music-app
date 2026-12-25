import Foundation

/// "Pick a few artists" (0.53.0): who is shown and who is picked. Pure; tested on Ubuntu.
struct ArtistPicking: Equatable, Sendable {
    /// In a row of the page.
    static let columns = 3

    /// The page without a search.
    private(set) var shown: [BrowseArtist] = []
    /// In the order picked.
    private(set) var picked: [BrowseArtist]

    /// `followed`: those already in Library stand first and are picked.
    init(followed: [BrowseArtist] = []) {
        picked = followed
        shown = followed
    }

    func isPicked(_ id: String) -> Bool {
        picked.contains { $0.id == id }
    }

    mutating func addPopular(_ artists: [BrowseArtist]) {
        shown += fresh(artists)
    }

    /// Returns true when the artist is now picked. One found by searching joins the page, at the top.
    @discardableResult
    mutating func toggle(_ artist: BrowseArtist) -> Bool {
        if let place = picked.firstIndex(where: { $0.id == artist.id }) {
            picked.remove(at: place)
            return false
        }
        picked.append(artist)
        if !shown.contains(where: { $0.id == artist.id }) { shown.insert(artist, at: 0) }
        return true
    }

    /// A row of artists like this one, under its own row: nothing above or beside it moves.
    mutating func addSimilar(_ artists: [BrowseArtist], to id: String) {
        guard let place = shown.firstIndex(where: { $0.id == id }) else { return }
        let next = min((place / Self.columns + 1) * Self.columns, shown.count)
        shown.insert(contentsOf: fresh(artists).prefix(Self.columns), at: next)
    }

    /// Without those already there and without doubles.
    private func fresh(_ artists: [BrowseArtist]) -> [BrowseArtist] {
        var known = Set(shown.map(\.id))
        return artists.filter { known.insert($0.id).inserted }
    }
}

extension BrowseParser {
    /// Artists standing in rows (0.53.0): YouTube Music's charts (`browse FEmusic_charts`) and a search for
    /// artists only. Empty when there are none.
    static func artistRows(_ data: Data) throws -> [BrowseArtist] {
        var rows: [Object] = []
        collect("musicResponsiveListItemRenderer", in: try object(data), into: &rows)
        var seen = Set<String>()
        return rows.compactMap { row -> BrowseArtist? in
            guard pageType(row["navigationEndpoint"]) == "MUSIC_PAGE_TYPE_ARTIST", let id = browseID(row["navigationEndpoint"]),
                  let column = dict(row, "flexColumns", 0, "musicResponsiveListItemFlexColumnRenderer") else { return nil }
            let name = text(column["text"])
            guard !name.isEmpty, seen.insert(id).inserted else { return nil }
            return BrowseArtist(id: id, name: name, photoURL: largestThumbnail(row["thumbnail"]))
        }
    }
}
