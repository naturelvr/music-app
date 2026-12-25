import Foundation

/// Artist pages, album pages, discography lists and song links through YouTube Music's internal
/// web API (`browse`, `next`, `search`), like `YTMusicSearch`. No sign-in. Parsing is in
/// `BrowseParser` (Sources/BrowseLogic, tested on Ubuntu). 0.18.0.
enum YTMusicBrowse {
    static func artist(_ id: String) async throws -> ArtistPage {
        let data = try await post("browse", ["browseId": id])
        return try BrowseParser.artist(data)
    }

    static func album(_ id: String) async throws -> AlbumPage {
        let data = try await post("browse", ["browseId": id])
        return try BrowseParser.album(data)
    }

    /// A discography grid ("Singles & EPs" / "Albums" more link).
    static func releases(_ link: BrowseLink, defaultKind: ReleaseKind) async throws -> [BrowseRelease] {
        var body: [String: String] = ["browseId": link.browseID]
        if let params = link.params { body["params"] = params }
        let data = try await post("browse", body)
        return try BrowseParser.releases(data, defaultKind: defaultKind)
    }

    /// A song list (an artist's full top songs: a playlist id starting with VL).
    static func tracks(_ link: BrowseLink) async throws -> [BrowseTrack] {
        var body: [String: String] = ["browseId": link.browseID]
        if let params = link.params { body["params"] = params }
        let data = try await post("browse", body)
        return try BrowseParser.listTracks(data)
    }

    /// The artist and album of any song (the player's `next` answer for its video id).
    static func songLinks(videoID: String) async throws -> SongLinks {
        let data = try await post("next", ["videoId": videoID, "isAudioOnly": "true"])
        return try BrowseParser.songLinks(data, videoID: videoID)
    }

    /// 0.19.0: a YouTube Music playlist (browse id VL...): header and the first 100 tracks.
    static func playlist(_ id: String) async throws -> PlaylistPage {
        try BrowseParser.playlist(try await post("browse", ["browseId": id]))
    }

    /// The next 100 tracks of a playlist.
    static func playlistMore(_ token: String) async throws -> (tracks: [BrowseTrack], continuation: String?) {
        try BrowseParser.playlistMore(try await post("browse", ["continuation": token]))
    }

    /// 0.21.0: Home's first answer (3 shelves, the token for the rest, the visitor id).
    static func home() async throws -> HomeFeedPage {
        try BrowseParser.home(try await post("browse", ["browseId": "FEmusic_home"]))
    }

    /// A further piece of Home: only answers with the first answer's visitor id.
    static func homeMore(_ token: String, visitorData: String?) async throws -> HomeFeedPage {
        try BrowseParser.homeMore(try await post("browse", ["continuation": token], visitorData: visitorData))
    }

    /// World-famous artists (0.55.0, Nikola): those in the US and UK charts of YouTube Music, 40 each, most
    /// subscribers first. The chart of the connection's own country showed names nobody knew: a VPN gives another
    /// country's, and many countries have none.
    static func popularArtists() async throws -> [BrowseArtist] {
        async let us = chart("US")
        async let uk = chart("GB")
        let charts = await [us, uk]
        guard charts.contains(where: { (try? $0.get())?.isEmpty == false }) else { return try charts[0].get().map(\.artist) }
        return ArtistPicking.mostFamous(charts.flatMap { (try? $0.get()) ?? [] })
    }

    private static func chart(_ country: String) async -> Result<[ChartArtist], any Error> {
        do {
            return .success(try BrowseParser.chartRows(try await post("browse", [
                "browseId": "FEmusic_charts", "formData": ["selectedValues": [country]],
            ])))
        } catch {
            return .failure(error)
        }
    }

    // MARK: A pasted link (0.43.0)

    /// The one row a YouTube link stands for in Search; nil when there is nothing to show.
    static func item(for link: PastedLink) async throws -> SearchItem? {
        switch link {
        case let .video(id):
            let data = try await post("next", ["videoId": id, "isAudioOnly": "true"])
            return try BrowseParser.video(data, videoID: id).map(SearchItem.song)
        case let .playlist(id):
            let page = try await playlist(id)
            return .playlist(SearchPlaylist(id: id, title: page.title, owner: page.owner, artworkURL: page.artworkURL))
        case let .albumList(id):
            let songs = try await tracks(BrowseLink(browseID: "VL" + id))
            guard let albumID = songs.lazy.compactMap(\.albumID).first else { return nil }
            return try await item(for: .album(albumID))
        case let .album(id):
            let page = try await album(id)
            let release = BrowseRelease(id: id, title: page.title, kind: page.kind, year: page.year,
                                        artworkURL: page.artworkURL)
            return .album(SearchAlbum(release: release, artist: page.artist, artistID: page.artistID, isExplicit: false))
        case let .artist(id):
            let page = try await artist(id)
            // A channel without music would open an empty page.
            guard !(page.topSongs.isEmpty && page.albums.isEmpty && page.singles.isEmpty) else { return nil }
            return .artist(BrowseArtist(id: id, name: page.name, photoURL: page.photoURL))
        case let .name(path):
            let data = try await post("navigation/resolve_url", ["url": "https://music.youtube.com" + path])
            guard let id = try BrowseParser.resolvedPage(data) else { return nil }
            return try await item(for: .artist(id))
        case .other:
            return nil
        }
    }

    // MARK: Import (0.49.0)

    /// A page of a playlist and its rows as the import needs them. `token`: the next page.
    static func importPlaylist(_ id: String) async throws -> (page: PlaylistPage, rows: [TypedTrack]) {
        let data = try await post("browse", ["browseId": id])
        return (try BrowseParser.playlist(data), try BrowseParser.typedPlaylist(data))
    }

    static func importPlaylistMore(_ token: String) async throws -> (rows: [TypedTrack], continuation: String?) {
        let data = try await post("browse", ["continuation": token])
        return (try BrowseParser.typedPlaylist(data), try BrowseParser.playlistMore(data).continuation)
    }

    /// Songs by their ids, those that are gone left out. One id that never existed spoils the whole request
    /// (HTTP 404), so it is asked again in halves.
    static func songs(_ videoIDs: [String]) async throws -> [String: TypedTrack] {
        do {
            return try BrowseParser.queuedTracks(try await post("music/get_queue", ["videoIds": videoIDs]))
        } catch SearchError.http(status: 404, _) {
            guard videoIDs.count > 1 else { return [:] }
            let half = videoIDs.count / 2
            let first = try await songs(Array(videoIDs[..<half]))
            return try await first.merging(songs(Array(videoIDs[half...]))) { mine, _ in mine }
        }
    }

    // MARK: Request

    private static func post(_ endpoint: String, _ fields: [String: Any],
                             visitorData: String? = nil) async throws -> Data {
        guard let url = URL(string: "https://music.youtube.com/youtubei/v1/\(endpoint)?prettyPrint=false") else {
            throw SearchError.http(status: 0, detail: "bad endpoint \(endpoint)")
        }
        var client: [String: Any] = [
            "clientName": "WEB_REMIX",
            "clientVersion": YTMusicSearch.clientVersion,
            "hl": "en",
            "gl": Locale.current.region?.identifier ?? "US",
        ]
        if let visitorData { client["visitorData"] = visitorData }
        var body: [String: Any] = ["context": ["client": client]]
        for (key, value) in fields {
            // `isAudioOnly` is a JSON true, not a string.
            body[key] = key == "isAudioOnly" ? true : value
        }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError {
            throw await YTMusicSearch.networkFailure(error)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let host = response.url?.host() ?? "?"
        let detail = "\(endpoint): HTTP \(status), \(data.count / 1024) KB, from \(host)"
        guard host == url.host() else { throw SearchError.refused(detail: detail + ", " + YTMusicSearch.preview(data)) }
        switch status {
        case 200: return data
        case 401, 403, 429, 451, 503: throw SearchError.refused(detail: detail + ", " + YTMusicSearch.preview(data))
        default: throw SearchError.http(status: status, detail: detail + ", " + YTMusicSearch.preview(data))
        }
    }
}

extension Song {
    /// A row of an artist page, album or list. `artworkURL` falls back to `cover` (album rows).
    init(_ track: BrowseTrack, cover: String? = nil) {
        self.init(videoID: track.videoID, title: track.title, artist: track.artist, album: track.album,
                  duration: track.duration, artworkURL: (track.artworkURL ?? cover).flatMap(URL.init(string:)),
                  isExplicit: track.isExplicit, isVideo: track.isVideo)
        artistID = track.artistID
        albumID = track.albumID
    }
}

/// Short user-facing text for a failed page load.
enum BrowseFailure {
    static func message(_ error: any Error) -> String {
        if let search = error as? SearchError {
            if case .offline = search { return ArtistStrings.offline }
            return ArtistStrings.loadFailed
        }
        return ArtistStrings.loadFailed
    }

    /// The phone had no internet: the page loads again when it is back (`LoadAgain`).
    static func isOffline(_ error: any Error) -> Bool {
        if case .offline? = error as? SearchError { true } else { false }
    }

    static func detail(_ error: any Error) -> String {
        if let search = error as? SearchError { return search.detail }
        if let parse = error as? BrowseParseError { return "parse: \(parse)" }
        return String(describing: error)
    }
}
