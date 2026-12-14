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
        let (data, response) = try await URLSession.shared.data(for: request)
        let received = clock.now

        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw SearchError.http(status: http.statusCode)
        }
        let songs = try Self.parse(data)
        let parsed = clock.now

        return SearchResult(
            songs: songs,
            timing: SearchTiming(
                networkMs: (received - start).milliseconds,
                parseMs: (parsed - received).milliseconds,
                bytes: data.count
            )
        )
    }

    // MARK: Parsing
    // The response is deeply nested and changes shape now and then, so this
    // looks for song rows anywhere in it and skips rows it can't read.

    static func parse(_ data: Data) throws -> [Song] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else {
            throw SearchError.unreadableResponse
        }
        var rows: [[String: Any]] = []
        collect("musicResponsiveListItemRenderer", in: root, into: &rows)

        var seen = Set<String>()
        return rows.compactMap(song(from:)).filter { seen.insert($0.videoID).inserted }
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

        return Song(videoID: videoID, title: title, artist: artist, album: album, duration: duration, artworkURL: artworkURL)
    }
}
