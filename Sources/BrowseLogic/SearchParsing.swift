import Foundation

/// Phase 5, build 3 (0.19.0, approved demo `design/phase5/SearchDemo.html`): Search shows
/// YouTube Music's unfiltered answer as one list (songs, artists, albums / singles / EPs,
/// playlists), without the top card, chips or "More releases". Videos, podcasts, episodes and
/// profiles are dropped. When the top result is an album or EP, its songs follow it. Also the
/// YouTube playlist page (`browse` with a VL... id). Pure; tested on Ubuntu with trimmed real
/// answers (fetched 20 Dec 2026, hl=en).

/// An album, single or EP row in Search.
struct SearchAlbum: Hashable, Sendable {
    var release: BrowseRelease
    var artist: String
    var artistID: String?
    var isExplicit: Bool
}

/// A playlist row in Search, or a playlist to open.
struct SearchPlaylist: Hashable, Sendable {
    /// The browse id (VL...).
    var id: String
    var title: String
    /// "Felipe", "YouTube Music".
    var owner: String
    var artworkURL: String?
}

enum SearchItem: Hashable, Sendable {
    case song(BrowseTrack)
    case artist(BrowseArtist)
    case album(SearchAlbum)
    case playlist(SearchPlaylist)

    /// Stable id for lists (a song can't appear twice; see `SearchLogic.merge`).
    var key: String {
        switch self {
        case let .song(track): "song:" + track.videoID
        case let .artist(artist): "artist:" + artist.id
        case let .album(album): "album:" + album.release.id
        case let .playlist(playlist): "playlist:" + playlist.id
        }
    }
}

/// YouTube Music's answer, read in its own order.
struct SearchPage: Equatable, Sendable {
    var items: [SearchItem]
    /// What was left out, by kind ("Video", "Podcast", ...), for the debug screen.
    var dropped: [String]
}

/// A YouTube Music playlist page.
struct PlaylistPage: Equatable, Sendable {
    var title: String
    /// "Eleni Aggel", "YouTube Music"; empty when not given.
    var owner: String
    /// "23M views" for community playlists; nil for YouTube's own (they give no views).
    var views: String?
    /// The count YouTube gives ("147 tracks" -> 147), which can be more than `tracks` until all
    /// pages have loaded.
    var trackCount: Int?
    var artworkURL: String?
    var tracks: [BrowseTrack]
    /// The next page of tracks (100 per page), if any.
    var continuation: String?
}

extension BrowseParser {
    // MARK: Search (unfiltered)

    static func search(_ data: Data) throws -> SearchPage {
        let root = try object(data)
        guard let section = dict(root, "contents", "tabbedSearchResultsRenderer", "tabs", 0, "tabRenderer", "content",
                                 "sectionListRenderer") else {
            throw BrowseParseError.unexpected(shape: shape(root))
        }
        var page = SearchPage(items: [], dropped: [])
        for block in list(section, "contents") {
            if let card = dict(block, "musicCardShelfRenderer") {
                readCard(card, into: &page)
            } else {
                // Rows come one per itemSectionRenderer (2026) or in a musicShelfRenderer (older).
                var rows: [Object] = []
                for container in ["itemSectionRenderer", "musicShelfRenderer"] {
                    for row in list(block, container, "contents") {
                        if let item = dict(row, "musicResponsiveListItemRenderer") { rows.append(item) }
                    }
                }
                for row in rows { readRow(row, into: &page) }
            }
        }
        return page
    }

    /// The top card: the result itself, then (artist cards) the songs inside it.
    private static func readCard(_ card: Object, into page: inout SearchPage) {
        let parts = splitParts(runs(card["subtitle"]))
        let label = parts.first ?? ""
        let titleRun = dict(card, "title", "runs", 0)
        let endpoint = titleRun?["navigationEndpoint"] ?? card["onTap"]
        let title = text(card["title"])
        let thumbnail = largestThumbnail(card["thumbnail"])
        let explicit = isExplicit(card["subtitleBadges"])
        switch label {
        case "Artist":
            if let id = browseID(endpoint), !title.isEmpty {
                page.items.append(.artist(BrowseArtist(id: id, name: title, photoURL: thumbnail)))
            }
        case "Album", "Single", "EP":
            if let id = browseID(endpoint), !title.isEmpty {
                let artistRun = runs(card["subtitle"]).first(where: isArtistRun)
                let release = BrowseRelease(id: id, title: title, kind: kind([label], default: .album),
                                            year: year(parts), artworkURL: thumbnail)
                page.items.append(.album(SearchAlbum(release: release, artist: parts.count > 1 ? parts[1] : "",
                                                     artistID: browseID(artistRun?["navigationEndpoint"]),
                                                     isExplicit: explicit)))
            }
        case "Song":
            let videoID = string(endpoint, "watchEndpoint", "videoId")
            if let videoID, !title.isEmpty {
                let artistRun = runs(card["subtitle"]).first(where: isArtistRun)
                var track = BrowseTrack(videoID: videoID, title: title, artist: parts.count > 1 ? parts[1] : "")
                track.artistID = browseID(artistRun?["navigationEndpoint"])
                track.artworkURL = thumbnail
                track.isExplicit = explicit
                page.items.append(.song(track))
            }
        case "Playlist":
            if let id = browseID(endpoint), !title.isEmpty {
                page.items.append(.playlist(SearchPlaylist(id: id, title: title, owner: parts.count > 1 ? parts[1] : "",
                                                           artworkURL: thumbnail)))
            }
        default:
            page.dropped.append(label.isEmpty ? "Card" : label)
        }
        // An artist card's songs say only "Song • 4:56": their artist is the card's.
        let cardArtist = label == "Artist" ? title : nil
        for row in list(card, "contents") {
            if let item = dict(row, "musicResponsiveListItemRenderer") {
                readRow(item, into: &page, fallbackArtist: cardArtist, fallbackArtistID: browseID(endpoint))
            }
        }
    }

    /// A list row. Its second column starts with the kind: "Song • Artist", "Album • Artist • 2016",
    /// "Playlist • Owner • 5.5M views", "Artist • 124M monthly audience", "Video • ...", ...
    private static func readRow(_ row: Object, into page: inout SearchPage, fallbackArtist: String? = nil,
                                fallbackArtistID: String? = nil) {
        let columns: [[Object]] = list(row, "flexColumns").map {
            runs(at($0, "musicResponsiveListItemFlexColumnRenderer", "text"))
        }
        guard columns.count > 1 else { return }
        let title = columns[0].compactMap { $0["text"] as? String }.joined()
        let parts = splitParts(columns[1])
        let label = parts.first ?? ""
        let artistRun = columns[1].first(where: isArtistRun)
        let thumbnail = largestThumbnail(row["thumbnail"])
        let explicit = isExplicit(row["badges"])
        guard !title.isEmpty else { return }
        switch label {
        case "Song":
            guard var track = Self.track(row) else { return }
            // `track` reads "Song • Artist" as the artist text; keep only the artist part (not a
            // duration or play count).
            let named = parts.dropFirst().first { !isDuration($0) && !isPlays($0) }
            track.artist = named ?? fallbackArtist ?? ""
            track.artistID = browseID(artistRun?["navigationEndpoint"]) ?? (named == nil ? fallbackArtistID : nil)
            if let duration = parts.dropFirst().first(where: isDuration) { track.duration = duration }
            if track.plays == nil, columns.count > 2 {
                let third = columns[2].compactMap { $0["text"] as? String }.joined()
                if isPlays(third) { track.plays = third }
            }
            page.items.append(.song(track))
        case "Artist":
            guard let id = browseID(row["navigationEndpoint"]) else { return }
            page.items.append(.artist(BrowseArtist(id: id, name: title, photoURL: thumbnail)))
        case "Album", "Single", "EP":
            guard let id = browseID(row["navigationEndpoint"]) else { return }
            let release = BrowseRelease(id: id, title: title, kind: kind([label], default: .album), year: year(parts),
                                        artworkURL: thumbnail)
            page.items.append(.album(SearchAlbum(release: release, artist: parts.count > 1 ? parts[1] : "",
                                                 artistID: browseID(artistRun?["navigationEndpoint"]),
                                                 isExplicit: explicit)))
        case "Playlist":
            guard let id = browseID(row["navigationEndpoint"]) else { return }
            page.items.append(.playlist(SearchPlaylist(id: id, title: title, owner: parts.count > 1 ? parts[1] : "",
                                                       artworkURL: thumbnail)))
        default:
            page.dropped.append(label.isEmpty ? "Row" : label)
        }
    }

    /// The runs' text split at " • ", trimmed, empty parts left out.
    static func splitParts(_ runs: [Object]) -> [String] {
        runs.compactMap { $0["text"] as? String }.joined()
            .components(separatedBy: " • ")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// An artist link: by page type, or (top cards, whose runs carry no page type) a UC... id.
    static func isArtistRun(_ run: Object) -> Bool {
        pageType(run["navigationEndpoint"]) == "MUSIC_PAGE_TYPE_ARTIST"
            || browseID(run["navigationEndpoint"])?.hasPrefix("UC") == true
    }

    static func isExplicit(_ badges: Any?) -> Bool {
        list(badges).contains { string($0, "musicInlineBadgeRenderer", "icon", "iconType") == "MUSIC_EXPLICIT_BADGE" }
    }

    // MARK: Playlist page (browse, VL... id)

    static func playlist(_ data: Data) throws -> PlaylistPage {
        let root = try object(data)
        guard let header = dict(root, "contents", "twoColumnBrowseResultsRenderer", "tabs", 0, "tabRenderer", "content",
                                "sectionListRenderer", "contents", 0, "musicResponsiveHeaderRenderer") else {
            throw BrowseParseError.unexpected(shape: shape(root))
        }
        let title = text(header["title"])
        guard !title.isEmpty else { throw BrowseParseError.unexpected(shape: shape(root)) }
        let owner = string(header, "facepile", "avatarStackViewModel", "text", "content")
            ?? text(header["straplineTextOne"])
        let meta = splitParts(runs(header["secondSubtitle"]))
        let views = meta.first { $0.hasSuffix(" views") || $0.hasSuffix(" view") }
        let count = meta.lazy.compactMap(trackCount).first

        let shelf = list(root, "contents", "twoColumnBrowseResultsRenderer", "secondaryContents", "sectionListRenderer",
                         "contents").lazy.compactMap { dict($0, "musicPlaylistShelfRenderer") }.first
        let (tracks, continuation) = playlistRows(list(shelf, "contents"))
        return PlaylistPage(title: title, owner: owner, views: views, trackCount: count,
                            artworkURL: largestThumbnail(header["thumbnail"]), tracks: tracks, continuation: continuation)
    }

    /// A further page of a playlist's tracks (`browse` with `continuation`).
    static func playlistMore(_ data: Data) throws -> (tracks: [BrowseTrack], continuation: String?) {
        let root = try object(data)
        let actions = list(root, "onResponseReceivedActions")
        guard let items = actions.lazy.compactMap({ dict($0, "appendContinuationItemsAction") }).first?["continuationItems"]
                as? [Any] else {
            throw BrowseParseError.unexpected(shape: shape(root))
        }
        return playlistRows(items)
    }

    private static func playlistRows(_ items: [Any]) -> ([BrowseTrack], String?) {
        var tracks: [BrowseTrack] = []
        var continuation: String?
        for item in items {
            if let row = dict(item, "musicResponsiveListItemRenderer") {
                if let track = Self.track(row) { tracks.append(track) }
            } else if let token = string(item, "continuationItemRenderer", "continuationEndpoint", "continuationCommand",
                                         "token") {
                continuation = token
            }
        }
        return (tracks, continuation)
    }

    /// "147 tracks" / "53 songs" / "1 song" -> the number (commas allowed).
    static func trackCount(_ part: String) -> Int? {
        let words = part.split(separator: " ")
        guard words.count == 2, ["track", "tracks", "song", "songs"].contains(String(words[1])) else { return nil }
        return Int(words[0].replacingOccurrences(of: ",", with: ""))
    }
}

/// Search rules (approved demo). Pure.
enum SearchLogic {
    /// Waits this long after the last letter before asking (Nikola: 150 ms, was 350).
    static let debounceMilliseconds = 150

    /// Whether the top result's songs should follow it: albums and EPs. A single's one song is
    /// already in YouTube's list.
    static func expandsTop(_ page: SearchPage) -> SearchAlbum? {
        guard case let .album(album)? = page.items.first, album.release.kind != .single else { return nil }
        return album
    }

    /// YouTube's list with the album's songs right after the top album. Songs already in the
    /// list (same video id, or same title and artist) are taken out of the rest; nothing appears
    /// twice.
    static func merge(_ page: SearchPage, albumTracks: [BrowseTrack]) -> [SearchItem] {
        guard !page.items.isEmpty else { return [] }
        var seen = Set<String>()
        var titles = Set<String>()
        var result: [SearchItem] = []
        /// `album`: the album's own songs all stay (an album can have two "Interlude"s).
        func add(_ item: SearchItem, album: Bool = false) {
            if case let .song(track) = item {
                let name = fold(track.title) + "|" + fold(track.artist)
                guard album || !titles.contains(name) else { return }
                titles.insert(name)
            }
            guard seen.insert(item.key).inserted else { return }
            result.append(item)
        }
        add(page.items[0])
        for track in albumTracks { add(.song(track), album: true) }
        for item in page.items.dropFirst() { add(item) }
        return result
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            .trimmingCharacters(in: .whitespaces)
    }

    /// The playlist's song count: YouTube's number, or the rows loaded if more.
    static func playlistCount(_ page: PlaylistPage) -> Int {
        max(page.trackCount ?? 0, page.tracks.count)
    }
}
