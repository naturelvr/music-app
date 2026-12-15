import Foundation

/// Songs-only search through YouTube Music's unofficial internal API
/// (the web client's `search` endpoint). No sign-in.
struct YTMusicSearch: SongSearch {
    /// The web client's version. YouTube rejects outdated versions; bump when
    /// searches start failing with an HTTP error.
    static let clientVersion = "1.20261208.01.00"
    /// Filter for "Songs" results.
    private static let songsFilter = "EgWKAQIIAWoMEA4QChADEAQQCRAF"
    private static let endpoint = URL(string: "https://music.youtube.com/youtubei/v1/search?prettyPrint=false")!

    func search(_ query: String) async throws -> SearchResult {
        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB_REMIX",
                    "clientVersion": Self.clientVersion,
                    "hl": "en",
                    "gl": Locale.current.region?.identifier ?? "US",
                ],
            ],
            "query": query,
            "params": Self.songsFilter,
        ]
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 10)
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
            throw await Self.networkFailure(error)
        }
        let received = clock.now

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let host = response.url?.host() ?? "?"
        var detail = "HTTP \(status), \(data.count / 1024) KB, from \(host)"

        // A redirect elsewhere (e.g. a consent page) is a refusal, whatever its status.
        guard host == Self.endpoint.host() else {
            throw SearchError.refused(detail: detail + ", " + Self.preview(data))
        }
        switch status {
        case 200: break
        case 401, 403, 429, 451, 503:
            throw SearchError.refused(detail: detail + ", " + Self.preview(data))
        default:
            throw SearchError.http(status: status, detail: detail + ", " + Self.preview(data))
        }

        let (songs, shape) = try Self.parse(data, detail: detail)
        detail += ", " + shape
        let parsed = clock.now

        return SearchResult(
            songs: songs,
            timing: SearchTiming(
                networkMs: (received - start).milliseconds,
                parseMs: (parsed - received).milliseconds,
                bytes: data.count
            ),
            detail: detail
        )
    }

    /// No network: say so. Otherwise a network that can't reach YouTube (timeouts,
    /// blocked connections) gets the VPN / switch-network advice.
    private static func networkFailure(_ error: URLError) async -> any Error {
        switch error.code {
        case .cancelled:
            return error
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
            return SearchError.offline
        default:
            if await !Connectivity.isOnline() { return SearchError.offline }
            return SearchError.refused(detail: "network error \(error.code.rawValue): \(error.localizedDescription)")
        }
    }

    /// The first 200 characters of an unexpected answer, on one line.
    private static func preview(_ data: Data) -> String {
        let text = String(decoding: data.prefix(600), as: UTF8.self)
            .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        return "starts: " + String(text.prefix(200))
    }

    // MARK: Parsing
    // The response is deeply nested and changes shape now and then, so this
    // looks for song rows anywhere in it and skips rows it can't read.

    /// Returns the songs and a short description of the response's shape.
    /// Zero songs only counts as "no results" if the response has the usual
    /// search-results structure; anything else is a refusal.
    static func parse(_ data: Data, detail: String = "") throws -> (songs: [Song], shape: String) {
        guard let root = try? JSONSerialization.jsonObject(with: data) else {
            throw SearchError.refused(detail: detail + ", not JSON, " + preview(data))
        }
        let keys = ((root as? [String: Any])?.keys.sorted() ?? []).joined(separator: ",")
        let shape = "keys: " + (keys.isEmpty ? "none" : keys)

        var rows: [[String: Any]] = []
        collect("musicResponsiveListItemRenderer", in: root, into: &rows)
        var seen = Set<String>()
        let songs = rows.compactMap(song(from:)).filter { seen.insert($0.videoID).inserted }
        if !songs.isEmpty { return (songs, shape) }

        var markers: [[String: Any]] = []
        collect("tabbedSearchResultsRenderer", in: root, into: &markers)
        collect("sectionListRenderer", in: root, into: &markers)
        let hasError = (root as? [String: Any])?["error"] != nil
        guard !markers.isEmpty, !hasError else {
            throw SearchError.refused(detail: detail + ", " + shape + ", no search results structure, " + preview(data))
        }
        return ([], shape + ", genuinely empty")
    }

    private static func collect(_ key: String, in node: Any, into rows: inout [[String: Any]]) {
        if let dict = node as? [String: Any] {
            for (k, value) in dict {
                if k == key, let row = value as? [String: Any] {
                    rows.append(row)
                } else {
                    collect(key, in: value, into: &rows)
                }
            }
        } else if let array = node as? [Any] {
            for value in array { collect(key, in: value, into: &rows) }
        }
    }

    private static func song(from row: [String: Any]) -> Song? {
        let columns = (row["flexColumns"] as? [[String: Any]] ?? []).map { column -> [[String: Any]] in
            let renderer = column["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any]
            let text = renderer?["text"] as? [String: Any]
            return text?["runs"] as? [[String: Any]] ?? []
        }
        guard let titleRuns = columns.first, !titleRuns.isEmpty else { return nil }

        let watchID = ((titleRuns.first?["navigationEndpoint"] as? [String: Any])?["watchEndpoint"] as? [String: Any])?["videoId"] as? String
        guard let videoID = (row["playlistItemData"] as? [String: Any])?["videoId"] as? String ?? watchID else {
            return nil
        }
        let title = titleRuns.compactMap { $0["text"] as? String }.joined()

        // Second column: "Artist • Album • 3:34"
        let details = (columns.count > 1 ? columns[1] : [])
            .compactMap { $0["text"] as? String }
            .joined()
            .components(separatedBy: " • ")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != "Song" }

        var parts = details
        let duration = parts.last.flatMap { $0.wholeMatch(of: /\d+(:\d{2})+/) != nil ? $0 : nil }
        if duration != nil { parts.removeLast() }
        let artist = parts.first ?? ""
        let album = parts.count > 1 ? parts[1] : nil

        let thumbnails = (((row["thumbnail"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any])?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
        let artworkURL = (thumbnails?.last?["url"] as? String).flatMap(URL.init(string:))

        // Checked 15 Dec 2026 against a real WEB_REMIX response: explicit rows carry
        // badges[].musicInlineBadgeRenderer.icon.iconType == "MUSIC_EXPLICIT_BADGE".
        let badges = row["badges"] as? [[String: Any]] ?? []
        let isExplicit = badges.contains {
            (($0["musicInlineBadgeRenderer"] as? [String: Any])?["icon"] as? [String: Any])?["iconType"] as? String == "MUSIC_EXPLICIT_BADGE"
        }

        return Song(videoID: videoID, title: title, artist: artist, album: album, duration: duration,
                    artworkURL: artworkURL, isExplicit: isExplicit)
    }
}
