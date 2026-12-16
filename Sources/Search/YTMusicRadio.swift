import Foundation

/// One page of a song's radio ("Up next" in YouTube Music).
struct RadioPage: Sendable {
    let songs: [Song]
    /// Token for the next page; nil when YouTube Music sent none.
    let continuation: String?
    /// HTTP status, size, response shape and row counts, for the debug screen.
    let detail: String
}

/// Recommended songs for a seed song. The rest of the app only sees this protocol.
protocol SongRadio: Sendable {
    /// The first page of the radio for `videoID`.
    func radio(for videoID: String) async throws -> RadioPage
    /// The page after `continuation` of the radio for `videoID`.
    func more(for videoID: String, continuation: String) async throws -> RadioPage
}

/// YouTube Music's own radio for a song: the web client's `next` endpoint with the
/// radio playlist `RDAMVM<videoId>` and params `wAEB`, the same request YouTube Music
/// uses for "Up next" (and ytmusicapi / RustyPipe use for their radio). Not
/// personalised (no sign-in). Same client and headers as `YTMusicSearch`.
struct YTMusicRadio: SongRadio {
    private static let endpoint = URL(string: "https://music.youtube.com/youtubei/v1/next?prettyPrint=false")!
    private static let params = "wAEB"

    func radio(for videoID: String) async throws -> RadioPage {
        try await request(videoID: videoID, continuation: nil)
    }

    func more(for videoID: String, continuation: String) async throws -> RadioPage {
        try await request(videoID: videoID, continuation: continuation)
    }

    private func request(videoID: String, continuation: String?) async throws -> RadioPage {
        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB_REMIX",
                    "clientVersion": YTMusicSearch.clientVersion,
                    "hl": "en",
                    "gl": Locale.current.region?.identifier ?? "US",
                ],
            ],
            "videoId": videoID,
            "playlistId": "RDAMVM" + videoID,
            "params": Self.params,
            "isAudioOnly": true,
            "enablePersistentPlaylistPanel": true,
            "tunerSettingValue": "AUTOMIX_SETTING_NORMAL",
        ]
        // Next pages: same body, token in the URL as ctoken and continuation (as ytmusicapi does).
        var url = Self.endpoint
        if let continuation {
            url.append(queryItems: [
                URLQueryItem(name: "ctoken", value: continuation),
                URLQueryItem(name: "continuation", value: continuation),
                URLQueryItem(name: "type", value: "next"),
            ])
        }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        let clock = ContinuousClock()
        let start = clock.now
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError {
            throw await YTMusicSearch.networkFailure(error)
        }
        let ms = Int((clock.now - start).milliseconds)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let host = response.url?.host() ?? "?"
        let detail = "\(continuation == nil ? "first page" : "next page"), HTTP \(status), \(data.count / 1024) KB, \(ms) ms, from \(host)"

        guard host == Self.endpoint.host() else {
            throw SearchError.refused(detail: detail + ", " + YTMusicSearch.preview(data))
        }
        switch status {
        case 200: break
        case 401, 403, 429, 451, 503:
            throw SearchError.refused(detail: detail + ", " + YTMusicSearch.preview(data))
        default:
            throw SearchError.http(status: status, detail: detail + ", " + YTMusicSearch.preview(data))
        }
        return try Self.parse(data, detail: detail)
    }

    // MARK: Parsing
    // Looks for rows and the token anywhere in the response, like search parsing,
    // so small shape changes don't break it. The shape is always logged.

    static func parse(_ data: Data, detail: String = "") throws -> RadioPage {
        guard let root = try? JSONSerialization.jsonObject(with: data) else {
            throw SearchError.refused(detail: detail + ", not JSON, " + YTMusicSearch.preview(data))
        }
        let keys = ((root as? [String: Any])?.keys.sorted() ?? []).joined(separator: ",")
        var rows: [[String: Any]] = []
        YTMusicSearch.collect("playlistPanelVideoRenderer", in: root, into: &rows)
        var seen = Set<String>()
        let songs = rows.compactMap(song(from:)).filter { seen.insert($0.videoID).inserted }

        var tokens: [[String: Any]] = []
        YTMusicSearch.collect("nextRadioContinuationData", in: root, into: &tokens)
        if tokens.isEmpty { YTMusicSearch.collect("nextContinuationData", in: root, into: &tokens) }
        let continuation = tokens.lazy.compactMap { $0["continuation"] as? String }.first

        var markers: [String] = []
        for key in ["singleColumnMusicWatchNextResultsRenderer", "musicQueueRenderer", "playlistPanelRenderer",
                    "playlistPanelContinuation"] {
            var found: [[String: Any]] = []
            YTMusicSearch.collect(key, in: root, into: &found)
            if !found.isEmpty { markers.append(key) }
        }
        let videos = songs.filter(\.isVideo).count
        let shape = "keys: \(keys.isEmpty ? "none" : keys); found: \(markers.isEmpty ? "none" : markers.joined(separator: ","))"
            + "; \(rows.count) rows, \(songs.count) songs (\(videos) videos), continuation \(continuation == nil ? "no" : "yes")"
        guard !songs.isEmpty || continuation != nil else {
            throw SearchError.refused(detail: detail + ", " + shape + ", " + YTMusicSearch.preview(data))
        }
        return RadioPage(songs: songs, continuation: continuation, detail: detail + ", " + shape)
    }

    private static func text(_ node: Any?) -> String {
        let runs = (node as? [String: Any])?["runs"] as? [[String: Any]] ?? []
        return runs.compactMap { $0["text"] as? String }.joined()
    }

    private static func song(from row: [String: Any]) -> Song? {
        let watch = (row["navigationEndpoint"] as? [String: Any])?["watchEndpoint"] as? [String: Any]
        guard let videoID = row["videoId"] as? String ?? watch?["videoId"] as? String else { return nil }
        let title = text(row["title"])
        guard !title.isEmpty else { return nil }

        // Byline runs: "Artist • Album • 2019" (songs) or "Artist • 1.2M views • …" (videos).
        // Artist = runs before the first " • "; album = the run that links to an album page.
        let runs = (row["longBylineText"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
        var artistParts: [String] = []
        var album: String?
        var pastArtist = false
        for run in runs {
            let value = run["text"] as? String ?? ""
            if value.trimmingCharacters(in: .whitespaces) == "•" { pastArtist = true; continue }
            if !pastArtist { artistParts.append(value) }
            let browse = (run["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any]
            let configs = browse?["browseEndpointContextSupportedConfigs"] as? [String: Any]
            let pageType = (configs?["browseEndpointContextMusicConfig"] as? [String: Any])?["pageType"] as? String
            if pageType == "MUSIC_PAGE_TYPE_ALBUM" { album = value }
        }
        var artist = artistParts.joined().trimmingCharacters(in: .whitespaces)
        if artist.isEmpty { artist = text(row["shortBylineText"]) }

        let length = text(row["lengthText"])
        let duration = length.wholeMatch(of: /\d+(:\d{2})+/) != nil ? length : nil

        let thumbnails = (row["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
        let artworkURL = (thumbnails?.last?["url"] as? String).flatMap(URL.init(string:))

        let badges = row["badges"] as? [[String: Any]] ?? []
        let isExplicit = badges.contains {
            (($0["musicInlineBadgeRenderer"] as? [String: Any])?["icon"] as? [String: Any])?["iconType"] as? String == "MUSIC_EXPLICIT_BADGE"
        }

        // OMV = official music video, UGC = user upload; ATV = audio track (a song).
        let videoType = (((watch?["watchEndpointMusicSupportedConfigs"] as? [String: Any])?["watchEndpointMusicConfig"]
            as? [String: Any])?["musicVideoType"] as? String)
        let isVideo = videoType == "MUSIC_VIDEO_TYPE_OMV" || videoType == "MUSIC_VIDEO_TYPE_UGC"

        return Song(videoID: videoID, title: title, artist: artist, album: album, duration: duration,
                    artworkURL: artworkURL, isExplicit: isExplicit, isVideo: isVideo)
    }
}
