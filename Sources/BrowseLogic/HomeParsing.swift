import Foundation

/// Home (Phase 5, build 5, 0.21.0): YouTube Music's home feed (`browse FEmusic_home`), signed out.
/// The first answer has 3 shelves and a continuation token; the rest come in further pages, and
/// those only answer when the request carries the first answer's `visitorData`.

/// A playlist, album or artist on a Home shelf.
struct HomeCard: Hashable, Sendable, Codable, Identifiable {
    enum Kind: String, Hashable, Sendable, Codable {
        case playlist, album, artist
    }

    /// The page's browse id (VL... playlist, MPREb_... album, UC... artist).
    var id: String
    var kind: Kind
    var title: String
    /// "Robbie Williams, Ed Sheeran, ..." / "Album • Artist" as YouTube writes it.
    var subtitle: String
    var artworkURL: String?
}

/// One Home section: covers (`cards`) or songs (`songs`), never both.
struct HomeShelf: Hashable, Sendable, Codable {
    var title: String
    /// The small line above the title ("THE HITS OF 2026"), when the shelf has one.
    var strapline: String?
    var cards: [HomeCard]
    var songs: [BrowseTrack]

    var isSongs: Bool { !songs.isEmpty }
}

/// One answer of the home feed.
struct HomeFeedPage: Equatable, Sendable {
    var shelves: [HomeShelf]
    /// The next page's token; nil at the end of Home.
    var continuation: String?
    /// Only in the first answer; sent with every further page.
    var visitorData: String?
}

/// What Home (0.34.0) takes from the feed, and how it writes it.
enum HomeLayout {
    /// The albums of YouTube's "New releases" shelf (its playlists are left out); nil when it isn't here.
    static func newReleases(in shelves: [HomeShelf]) -> [HomeCard]? {
        let shelf = shelves.first { $0.title.caseInsensitiveCompare("New releases") == .orderedSame }
        guard let albums = shelf?.cards.filter({ $0.kind == .album }), !albums.isEmpty else { return nil }
        return albums
    }

    /// "Album • Ariana Grande" -> "Ariana Grande".
    static func artist(of subtitle: String) -> String {
        guard let dot = subtitle.range(of: " • ") else { return subtitle }
        return String(subtitle[dot.upperBound...])
    }

    /// The title without "(feat. ...)" and "(Remastered ...)". Other versions ("Live", "Remix") stay.
    static func shortTitle(_ title: String) -> String {
        guard title.contains(where: { $0 == "(" || $0 == "[" }) else { return title }
        let extra = #"\s*[(\[](?![^()\[\]]*\b(?:live|acoustic|remix|mix|demo)\b)[^()\[\]]*\b(?:feat|ft|featuring|remaster|remastered)\b[^()\[\]]*[)\]]"#
        let short = title.replacingOccurrences(of: extra, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces)
        return short.isEmpty ? title : short
    }
}

extension BrowseParser {
    /// The first answer (`browse` with `browseId: FEmusic_home`).
    static func home(_ data: Data) throws -> HomeFeedPage {
        let root = try object(data)
        guard let sectionList = dict(root, "contents", "singleColumnBrowseResultsRenderer", "tabs", 0, "tabRenderer",
                                     "content", "sectionListRenderer") else {
            throw BrowseParseError.unexpected(shape: shape(root))
        }
        return HomeFeedPage(shelves: list(sectionList, "contents").compactMap(homeShelf),
                            continuation: continuation(sectionList),
                            visitorData: string(root, "responseContext", "visitorData"))
    }

    /// A further page (`browse` with `continuation`).
    static func homeMore(_ data: Data) throws -> HomeFeedPage {
        let root = try object(data)
        guard let next = dict(root, "continuationContents", "sectionListContinuation") else {
            throw BrowseParseError.unexpected(shape: shape(root))
        }
        return HomeFeedPage(shelves: list(next, "contents").compactMap(homeShelf),
                            continuation: continuation(next), visitorData: nil)
    }

    private static func continuation(_ node: Any?) -> String? {
        string(node, "continuations", 0, "nextContinuationData", "continuation")
    }

    /// A carousel shelf; nil without a title or anything playable in it.
    static func homeShelf(_ section: Any) -> HomeShelf? {
        guard let carousel = dict(section, "musicCarouselShelfRenderer") else { return nil }
        let header = dict(carousel, "header", "musicCarouselShelfBasicHeaderRenderer")
        let title = text(header?["title"]).trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return nil }
        let strap = text(header?["strapline"]).trimmingCharacters(in: .whitespaces)

        var cards: [HomeCard] = []
        var songs: [BrowseTrack] = []
        for entry in list(carousel, "contents") {
            if let row = dict(entry, "musicResponsiveListItemRenderer") {
                if let song = track(row) { songs.append(splitPlays(song)) }
            } else if let item = dict(entry, "musicTwoRowItemRenderer") {
                if let card = homeCard(item) {
                    cards.append(card)
                } else if let song = twoRowSong(item) {
                    songs.append(song)
                }
            }
        }
        // A shelf is one kind; a stray item of the other kind is left out.
        if songs.count > cards.count { cards = [] } else { songs = [] }
        guard !cards.isEmpty || !songs.isEmpty else { return nil }
        return HomeShelf(title: title, strapline: strap.isEmpty ? nil : strap, cards: cards, songs: songs)
    }

    /// Home song rows put the artist and the plays in one column ("Mariah Carey • 2.6B plays").
    static func splitPlays(_ song: BrowseTrack) -> BrowseTrack {
        var song = song
        // No artist link: the whole column was read as the plays.
        if song.artist.isEmpty, let plays = song.plays, plays.contains(" • ") { song.artist = plays }
        guard let cut = song.artist.range(of: " • ", options: .backwards) else { return song }
        let tail = String(song.artist[cut.upperBound...])
        guard isPlays(tail) else { return song }
        song.plays = tail
        song.artist = String(song.artist[..<cut.lowerBound])
        return song
    }

    static func homeCard(_ item: Object) -> HomeCard? {
        let endpoint = item["navigationEndpoint"]
        guard let id = browseID(endpoint) else { return nil }
        let kind: HomeCard.Kind
        switch pageType(endpoint) {
        case "MUSIC_PAGE_TYPE_PLAYLIST": kind = .playlist
        case "MUSIC_PAGE_TYPE_ALBUM": kind = .album
        case "MUSIC_PAGE_TYPE_ARTIST": kind = .artist
        default: return nil // podcasts, episodes, ...: no page for them
        }
        let title = text(item["title"])
        guard !title.isEmpty else { return nil }
        return HomeCard(id: id, kind: kind, title: title, subtitle: text(item["subtitle"]),
                        artworkURL: largestThumbnail(item["thumbnailRenderer"]))
    }

    /// A song or video shown as a cover (a watch link instead of a page).
    static func twoRowSong(_ item: Object) -> BrowseTrack? {
        guard let videoID = string(item, "navigationEndpoint", "watchEndpoint", "videoId") else { return nil }
        let title = text(item["title"])
        guard !title.isEmpty else { return nil }
        let subtitle = runs(item["subtitle"])
        let artistRun = subtitle.first { pageType($0["navigationEndpoint"]) == "MUSIC_PAGE_TYPE_ARTIST" }
        var song = BrowseTrack(videoID: videoID, title: title,
                               artist: (artistRun?["text"] as? String) ?? text(item["subtitle"]))
        song.artistID = browseID(artistRun?["navigationEndpoint"])
        song.artworkURL = largestThumbnail(item["thumbnailRenderer"])
        return song
    }
}
