import Foundation

/// Reads YouTube Music answers into the browse models. The answers are deeply nested and change
/// shape now and then, so rows are found by renderer name and read field by field; a row that
/// can't be read is skipped, never fatal.
enum BrowseParser {
    typealias Object = [String: Any]

    // MARK: Artist page (browse, UC... id)

    static func artist(_ data: Data) throws -> ArtistPage {
        let root = try object(data)
        guard let header = dict(root, "header", "musicImmersiveHeaderRenderer")
            ?? dict(root, "header", "musicVisualHeaderRenderer") else {
            throw BrowseParseError.unexpected(shape: shape(root))
        }
        let name = text(header["title"])
        guard !name.isEmpty else { throw BrowseParseError.unexpected(shape: shape(root)) }

        var page = ArtistPage(name: name, photoURL: largestThumbnail(header["thumbnail"]),
                              listeners: listeners(text(header["monthlyListenerCount"])),
                              about: nil, topSongs: [], topSongsLink: nil, albums: [], albumsLink: nil,
                              singles: [], singlesLink: nil, featured: [], playlists: [], related: [])

        let sections = list(root, "contents", "singleColumnBrowseResultsRenderer", "tabs", 0, "tabRenderer",
                            "content", "sectionListRenderer", "contents")
        for section in sections {
            if let shelf = dict(section, "musicShelfRenderer") {
                // Top songs: the first song shelf.
                guard page.topSongs.isEmpty else { continue }
                page.topSongs = list(shelf, "contents").compactMap { track(dict($0, "musicResponsiveListItemRenderer")) }
                page.topSongsLink = link(at(shelf, "title", "runs", 0, "navigationEndpoint"))
                    ?? link(shelf["bottomEndpoint"])
            } else if let carousel = dict(section, "musicCarouselShelfRenderer") {
                readCarousel(carousel, into: &page)
            } else if let about = dict(section, "musicDescriptionShelfRenderer") {
                let body = text(about["description"]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !body.isEmpty { page.about = body }
            }
        }
        if page.about == nil {
            let body = text(header["description"]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty { page.about = body }
        }
        return page
    }

    private static func readCarousel(_ carousel: Object, into page: inout ArtistPage) {
        let titleRun = dict(carousel, "header", "musicCarouselShelfBasicHeaderRenderer", "title", "runs", 0)
        let title = (titleRun?["text"] as? String ?? "").lowercased()
        let more = link(titleRun?["navigationEndpoint"])
        let items = list(carousel, "contents").compactMap { dict($0, "musicTwoRowItemRenderer") }
        guard let first = items.first else { return }
        switch pageType(first["navigationEndpoint"]) {
        case "MUSIC_PAGE_TYPE_ALBUM":
            let isSingles = title.contains("single")
            let releases = items.compactMap { release($0, defaultKind: isSingles ? .single : .album) }
            if isSingles {
                page.singles = releases
                page.singlesLink = more
            } else if page.albums.isEmpty {
                page.albums = releases
                page.albumsLink = more
            }
        case "MUSIC_PAGE_TYPE_PLAYLIST":
            let tiles = items.compactMap(tile)
            if title.hasPrefix("featured") {
                page.featured = tiles
            } else if title.hasPrefix("playlists") {
                page.playlists = tiles
            }
        case "MUSIC_PAGE_TYPE_ARTIST":
            page.related = items.compactMap(artistTile)
        default:
            break // videos, live performances: not shown
        }
    }

    // MARK: Album page (browse, MPREb_... id)

    static func album(_ data: Data) throws -> AlbumPage {
        let root = try object(data)
        guard let header = dict(root, "contents", "twoColumnBrowseResultsRenderer", "tabs", 0, "tabRenderer", "content",
                                "sectionListRenderer", "contents", 0, "musicResponsiveHeaderRenderer") else {
            throw BrowseParseError.unexpected(shape: shape(root))
        }
        let title = text(header["title"])
        let subtitle = runs(header["subtitle"]).compactMap { $0["text"] as? String }
        let strap = runs(header["straplineTextOne"])
        let artistRun = strap.first { pageType($0["navigationEndpoint"]) == "MUSIC_PAGE_TYPE_ARTIST" }
        let artist = strap.compactMap { $0["text"] as? String }.joined()
        let cover = largestThumbnail(header["thumbnail"])

        let shelves = list(root, "contents", "twoColumnBrowseResultsRenderer", "secondaryContents",
                           "sectionListRenderer", "contents")
        let shelf = shelves.lazy.compactMap { dict($0, "musicShelfRenderer") }.first
        let tracks = list(shelf, "contents").compactMap { row -> BrowseTrack? in
            guard var item = track(dict(row, "musicResponsiveListItemRenderer")) else { return nil }
            if item.artist.isEmpty { item.artist = artist }
            if item.artworkURL == nil { item.artworkURL = cover }
            if item.album == nil { item.album = title }
            return item
        }
        return AlbumPage(title: title, kind: kind(subtitle, default: .album), year: year(subtitle), artist: artist,
                         artistID: browseID(artistRun?["navigationEndpoint"]), artworkURL: cover, tracks: tracks)
    }

    // MARK: Discography grid (browse, MPAD... id with params)

    static func releases(_ data: Data, defaultKind: ReleaseKind) throws -> [BrowseRelease] {
        let root = try object(data)
        var grids: [Object] = []
        collect("gridRenderer", in: root, into: &grids)
        guard let grid = grids.first else { throw BrowseParseError.unexpected(shape: shape(root)) }
        return list(grid, "items").compactMap { release(dict($0, "musicTwoRowItemRenderer"), defaultKind: defaultKind) }
    }

    // MARK: Song list (browse, VL... playlist id: an artist's full top songs)

    static func listTracks(_ data: Data) throws -> [BrowseTrack] {
        let root = try object(data)
        var rows: [Object] = []
        collect("musicResponsiveListItemRenderer", in: root, into: &rows)
        guard !rows.isEmpty else { throw BrowseParseError.unexpected(shape: shape(root)) }
        var seen = Set<String>()
        return rows.compactMap { track($0) }.filter { seen.insert($0.videoID).inserted }
    }

    // MARK: A song's artist and album (next, with its video id)

    static func songLinks(_ data: Data, videoID: String) throws -> SongLinks {
        let root = try object(data)
        var items: [Object] = []
        collect("playlistPanelVideoRenderer", in: root, into: &items)
        guard let item = items.first(where: { $0["videoId"] as? String == videoID }) ?? items.first else {
            throw BrowseParseError.unexpected(shape: shape(root))
        }
        var links = SongLinks()
        for run in runs(item["longBylineText"]) {
            let endpoint = run["navigationEndpoint"]
            let type = pageType(endpoint)
            if type == "MUSIC_PAGE_TYPE_ARTIST", links.artistID == nil {
                links.artistID = browseID(endpoint)
                links.artistName = run["text"] as? String
            } else if type == "MUSIC_PAGE_TYPE_ALBUM", links.albumID == nil {
                links.albumID = browseID(endpoint)
                links.albumTitle = run["text"] as? String
            }
        }
        return links
    }

    // MARK: One song or video (next, with its video id; a pasted link, 0.43.0)

    /// Nil when YouTube has nothing under this id.
    static func video(_ data: Data, videoID: String) throws -> BrowseTrack? {
        let root = try object(data)
        var items: [Object] = []
        collect("playlistPanelVideoRenderer", in: root, into: &items)
        return items.first { $0["videoId"] as? String == videoID }.flatMap(panelTrack)
    }

    /// A song of the player's list (`playlistPanelVideoRenderer`).
    static func panelTrack(_ item: Object) -> BrowseTrack? {
        let title = text(item["title"])
        guard let videoID = item["videoId"] as? String, !title.isEmpty else { return nil }
        // "Artist • Album • 2013" or "Channel • 3.1M views • 65K likes".
        let byline = runs(item["longBylineText"])
        var track = BrowseTrack(videoID: videoID, title: title, artist: splitParts(byline).first ?? "")
        for run in byline {
            let endpoint = run["navigationEndpoint"]
            if track.artistID == nil, pageType(endpoint) == "MUSIC_PAGE_TYPE_ARTIST" { track.artistID = browseID(endpoint) }
            if track.albumID == nil, pageType(endpoint) == "MUSIC_PAGE_TYPE_ALBUM" {
                track.albumID = browseID(endpoint)
                track.album = run["text"] as? String
            }
        }
        let length = text(item["lengthText"])
        if isDuration(length) { track.duration = length }
        track.artworkURL = string(list(item, "thumbnail", "thumbnails").max {
            number(at($0, "width")) < number(at($1, "width"))
        }, "url")
        let type = string(item, "navigationEndpoint", "watchEndpoint", "watchEndpointMusicSupportedConfigs",
                          "watchEndpointMusicConfig", "musicVideoType")
        track.isVideo = type != nil && type != "MUSIC_VIDEO_TYPE_ATV"
        track.isExplicit = isExplicit(item["badges"])
        return track
    }

    /// The page a "/@name" address belongs to (`navigation/resolve_url`): an artist or a channel (UC...).
    static func resolvedPage(_ data: Data) throws -> String? {
        let id = string(try object(data), "endpoint", "browseEndpoint", "browseId")
        return id?.hasPrefix("UC") == true ? id : nil
    }

    // MARK: Search top result (unfiltered search): an artist, if the query names one

    static func topArtist(_ data: Data) -> BrowseArtist? {
        guard let root = try? object(data) else { return nil }
        var cards: [Object] = []
        collect("musicCardShelfRenderer", in: root, into: &cards)
        guard let card = cards.first, let run = dict(card, "title", "runs", 0) else { return nil }
        let endpoint = run["navigationEndpoint"]
        guard pageType(endpoint) == "MUSIC_PAGE_TYPE_ARTIST", let id = browseID(endpoint),
              let name = run["text"] as? String, !name.isEmpty else { return nil }
        return BrowseArtist(id: id, name: name, photoURL: largestThumbnail(card["thumbnail"]))
    }

    // MARK: Rows and tiles

    /// A song row. Nil without a video id (unavailable songs) or a title.
    static func track(_ row: Object?) -> BrowseTrack? {
        guard let row else { return nil }
        let columns: [[Object]] = list(row, "flexColumns").map {
            runs(at($0, "musicResponsiveListItemFlexColumnRenderer", "text"))
        }
        guard let titleRuns = columns.first, !titleRuns.isEmpty else { return nil }
        let watchID = string(titleRuns[0], "navigationEndpoint", "watchEndpoint", "videoId")
        guard let videoID = string(row, "playlistItemData", "videoId") ?? watchID else { return nil }
        let title = titleRuns.compactMap { $0["text"] as? String }.joined()
        guard !title.isEmpty else { return nil }

        var track = BrowseTrack(videoID: videoID, title: title, artist: "")
        var looseArtist: String?
        for column in columns.dropFirst() {
            let joined = column.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespaces)
            guard !joined.isEmpty else { continue }
            let artistRun = column.first { pageType($0["navigationEndpoint"]) == "MUSIC_PAGE_TYPE_ARTIST" }
            let albumRun = column.first { pageType($0["navigationEndpoint"]) == "MUSIC_PAGE_TYPE_ALBUM" }
            if let artistRun, track.artist.isEmpty {
                track.artist = joined
                track.artistID = browseID(artistRun["navigationEndpoint"])
            } else if let albumRun {
                track.album = joined
                track.albumID = browseID(albumRun["navigationEndpoint"])
            } else if isPlays(joined) {
                track.plays = joined
            } else if isDuration(joined) {
                track.duration = joined
            } else if looseArtist == nil {
                looseArtist = joined
            }
        }
        if track.artist.isEmpty, let looseArtist { track.artist = looseArtist }
        for column in list(row, "fixedColumns") {
            let value = text(at(column, "musicResponsiveListItemFixedColumnRenderer", "text"))
            if isDuration(value) { track.duration = value }
        }
        track.artworkURL = largestThumbnail(row["thumbnail"])
        track.isExplicit = list(row, "badges").contains {
            string($0, "musicInlineBadgeRenderer", "icon", "iconType") == "MUSIC_EXPLICIT_BADGE"
        }
        return track
    }

    static func release(_ item: Object?, defaultKind: ReleaseKind) -> BrowseRelease? {
        guard let item,
              let id = browseID(item["navigationEndpoint"]) ?? browseID(at(item, "title", "runs", 0, "navigationEndpoint"))
        else { return nil }
        let title = text(item["title"])
        guard !title.isEmpty else { return nil }
        let subtitle = runs(item["subtitle"]).compactMap { $0["text"] as? String }
        return BrowseRelease(id: id, title: title, kind: kind(subtitle, default: defaultKind), year: year(subtitle),
                             artworkURL: largestThumbnail(item["thumbnailRenderer"]))
    }

    static func tile(_ item: Object) -> BrowseTile? {
        guard let id = browseID(item["navigationEndpoint"]) else { return nil }
        let title = text(item["title"])
        guard !title.isEmpty else { return nil }
        return BrowseTile(id: id, title: title, subtitle: text(item["subtitle"]),
                          artworkURL: largestThumbnail(item["thumbnailRenderer"]))
    }

    static func artistTile(_ item: Object) -> BrowseArtist? {
        guard let id = browseID(item["navigationEndpoint"]) else { return nil }
        let name = text(item["title"])
        guard !name.isEmpty else { return nil }
        return BrowseArtist(id: id, name: name, photoURL: largestThumbnail(item["thumbnailRenderer"]))
    }

    // MARK: Small readers

    /// "122M" from "122M monthly audience"; nil when the text has no number.
    static func listeners(_ text: String) -> String? {
        guard let first = text.split(separator: " ").first, first.contains(where: \.isNumber) else { return nil }
        return String(first)
    }

    /// "Single" / "EP" / "Album" anywhere in the subtitle ("Single • 2026"); else `fallback`.
    static func kind(_ subtitle: [String], default fallback: ReleaseKind) -> ReleaseKind {
        let parts = subtitle.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        if parts.contains("single") { return .single }
        if parts.contains("ep") { return .ep }
        if parts.contains("album") { return .album }
        return fallback
    }

    /// The last four-digit part of the subtitle ("Album • 2022" -> 2022).
    static func year(_ subtitle: [String]) -> Int? {
        for part in subtitle.reversed() {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            if trimmed.count == 4, trimmed.allSatisfy(\.isNumber), let value = Int(trimmed) { return value }
        }
        return nil
    }

    static func isPlays(_ text: String) -> Bool {
        text.hasSuffix(" plays") || text.hasSuffix(" play")
    }

    static func isDuration(_ text: String) -> Bool {
        text.wholeMatch(of: /\d+(:\d{2})+/) != nil
    }

    static func largestThumbnail(_ node: Any?) -> String? {
        var thumbnails = list(node, "musicThumbnailRenderer", "thumbnail", "thumbnails")
        if thumbnails.isEmpty { thumbnails = list(node, "croppedSquareThumbnailRenderer", "thumbnail", "thumbnails") }
        let best = thumbnails.max { number(at($0, "width")) < number(at($1, "width")) }
        return string(best, "url")
    }

    static func browseID(_ endpoint: Any?) -> String? {
        string(endpoint, "browseEndpoint", "browseId")
    }

    static func pageType(_ endpoint: Any?) -> String? {
        string(endpoint, "browseEndpoint", "browseEndpointContextSupportedConfigs",
               "browseEndpointContextMusicConfig", "pageType")
    }

    static func link(_ endpoint: Any?) -> BrowseLink? {
        guard let id = browseID(endpoint) else { return nil }
        return BrowseLink(browseID: id, params: string(endpoint, "browseEndpoint", "params"))
    }

    /// All runs' text joined, or `simpleText`.
    static func text(_ node: Any?) -> String {
        if let simple = string(node, "simpleText") { return simple }
        return runs(node).compactMap { $0["text"] as? String }.joined()
    }

    // MARK: JSON paths

    /// Walks `path` (String keys into objects, Int indices into arrays); nil where a step is missing.
    static func at(_ node: Any?, _ path: Any...) -> Any? {
        walk(node, path)
    }

    static func walk(_ node: Any?, _ path: [Any]) -> Any? {
        var current: Any? = node
        for step in path {
            guard let value = current else { return nil }
            if let key = step as? String {
                guard let object = value as? Object else { return nil }
                current = object[key]
            } else if let index = step as? Int {
                guard let array = value as? [Any], array.indices.contains(index) else { return nil }
                current = array[index]
            } else {
                return nil
            }
        }
        return current
    }

    static func dict(_ node: Any?, _ path: Any...) -> Object? {
        walk(node, path) as? Object
    }

    static func list(_ node: Any?, _ path: Any...) -> [Any] {
        walk(node, path) as? [Any] ?? []
    }

    static func string(_ node: Any?, _ path: Any...) -> String? {
        walk(node, path) as? String
    }

    static func runs(_ node: Any?) -> [Object] {
        list(node, "runs").compactMap { $0 as? Object }
    }

    static func number(_ node: Any?) -> Int {
        if let value = node as? Int { return value }
        if let value = node as? Double { return Int(value) }
        if let value = node as? NSNumber { return value.intValue }
        return 0
    }

    static func object(_ data: Data) throws -> Object {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? Object else { throw BrowseParseError.notJSON }
        if root["error"] != nil { throw BrowseParseError.unexpected(shape: shape(root)) }
        return root
    }

    static func shape(_ root: Object) -> String {
        "keys: " + root.keys.sorted().joined(separator: ",")
    }

    static func collect(_ key: String, in node: Any, into found: inout [Object]) {
        if let object = node as? Object {
            for (k, value) in object {
                if k == key, let row = value as? Object {
                    found.append(row)
                } else {
                    collect(key, in: value, into: &found)
                }
            }
        } else if let array = node as? [Any] {
            for value in array { collect(key, in: value, into: &found) }
        }
    }
}
