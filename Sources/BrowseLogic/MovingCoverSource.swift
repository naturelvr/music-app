import Foundation

/// The way from a song to its album's moving cover at Apple Music (0.46.0): album search, album page,
/// video. Not an official way: when Apple changes its page nothing is found and the still cover stays.
/// Pure; tested on Ubuntu.
enum MovingCoverSource {
    struct File: Equatable, Sendable {
        let url: URL
        let bytes: Int
    }

    /// Sharp enough for the player; the next size up is twice the download.
    private static let width = 1078

    // MARK: Album

    /// The same for every song of the album; nil without an album name.
    static func key(artist: String, album: String?) -> String? {
        let name = words(album ?? "")
        let artist = words(SameSong.artistKey(artist))
        guard !name.isEmpty, !artist.isEmpty else { return nil }
        return artist.joined(separator: " ") + "\n" + name.joined(separator: " ")
    }

    static func searchURL(artist: String, album: String) -> URL? {
        var parts = URLComponents(string: "https://itunes.apple.com/search")
        parts?.queryItems = [
            URLQueryItem(name: "entity", value: "album"), URLQueryItem(name: "limit", value: "10"),
            URLQueryItem(name: "country", value: "us"),
            URLQueryItem(name: "term", value: SameSong.artistKey(artist) + " " + album),
        ]
        // A plain "+" would arrive as a space.
        let query = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        parts?.percentEncodedQuery = query
        return parts?.url
    }

    /// Albums with the same artist and the same name; another edition has another cover.
    static func albumIDs(inSearch data: Data, key wanted: String) -> [Int]? {
        struct Answer: Decodable {
            struct Album: Decodable {
                let collectionId: Int?
                let collectionName: String?
                let artistName: String?
            }
            let results: [Album]
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        return answer.results.compactMap { album in
            guard let id = album.collectionId, let artist = album.artistName,
                  key(artist: artist, album: album.collectionName) == wanted else { return nil }
            return id
        }
    }

    /// Words that don't make it another album.
    private static let ignored: Set<String> = ["edition", "version", "explicit", "remaster", "remastered"]

    private static func words(_ text: String) -> [String] {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: #"\s+-\s+(single|ep)$"#, with: "", options: .regularExpression)
            // "(Remastered 2026)", "(2015 Remaster)": the year belongs to it.
            .replacingOccurrences(of: #"\b\d{4}\s+remaster(ed)?\b|\bremaster(ed)?\s+\d{4}\b"#, with: "",
                                  options: .regularExpression)
            .replacingOccurrences(of: "['’]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&", with: " and ")
        return plain.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !ignored.contains($0) }
    }

    // MARK: Album page

    static func pageURL(albumID: Int) -> URL? {
        URL(string: "https://music.apple.com/us/album/\(albumID)")
    }

    enum Page: Equatable, Sendable {
        /// The upright video's playlist.
        case video(URL)
        case still
        /// Not the page we know.
        case unknown
    }

    static func page(_ html: String) -> Page {
        guard let id = html.range(of: "serialized-server-data"),
              let open = html.range(of: ">", range: id.upperBound..<html.endIndex),
              let close = html.range(of: "</script>", range: open.upperBound..<html.endIndex),
              let root = try? JSONSerialization.jsonObject(with: Data(html[open.upperBound..<close.lowerBound].utf8)) else {
            return .unknown
        }
        var artwork: [Any] = []
        collect("tallVideoArtwork", in: root, into: &artwork)
        var videos: [Any] = []
        collect("video", in: artwork, into: &videos)
        guard let video = videos.lazy.compactMap({ $0 as? String }).compactMap(appleURL).first else { return .still }
        return .video(video)
    }

    private static func collect(_ key: String, in node: Any, into found: inout [Any]) {
        if let object = node as? [String: Any] {
            for (name, value) in object {
                if name == key { found.append(value) }
                collect(key, in: value, into: &found)
            }
        } else if let list = node as? [Any] {
            for value in list { collect(key, in: value, into: &found) }
        }
    }

    /// Only addresses of Apple's own servers.
    private static func appleURL(_ address: String) -> URL? {
        guard let url = URL(string: address), url.scheme == "https", let host = url.host(),
              host.hasSuffix(".apple.com") else { return nil }
        return url
    }

    // MARK: Video

    /// The playlist of the size we want, from the list of all sizes: the smallest one that is wide enough,
    /// in the format that needs the least data.
    static func variant(in playlist: String, at url: URL) -> URL? {
        struct Variant {
            let width: Int
            let bandwidth: Int
            let address: String
        }
        let lines = playlist.split(whereSeparator: \.isNewline).map(String.init)
        let all: [Variant] = zip(lines, lines.dropFirst()).compactMap { line, address in
            guard line.hasPrefix("#EXT-X-STREAM-INF:"), !address.hasPrefix("#"), line.contains(#"CODECS="hvc1"#),
                  !line.contains("VIDEO-RANGE=") || line.contains("VIDEO-RANGE=SDR"),
                  let size = line.firstMatch(of: #/RESOLUTION=(\d+)x\d+/#), let width = Int(size.1),
                  let rate = line.firstMatch(of: #/[:,]BANDWIDTH=(\d+)/#), let bandwidth = Int(rate.1) else { return nil }
            return Variant(width: width, bandwidth: bandwidth, address: address)
        }
        guard let best = all.map(\.width).filter({ $0 >= width }).min() ?? all.map(\.width).max(),
              let pick = all.filter({ $0.width == best }).min(by: { $0.bandwidth < $1.bandwidth }) else { return nil }
        return address(pick.address, at: url)
    }

    /// The one file all pieces of the playlist are in, and its length.
    static func file(in playlist: String, at url: URL) -> File? {
        let lines = playlist.split(whereSeparator: \.isNewline).map(String.init)
        let names = Set(lines.filter { !$0.hasPrefix("#") })
        guard names.count == 1, let name = names.first, let file = address(name, at: url) else { return nil }
        let ends = lines.compactMap { line -> Int? in
            guard line.hasPrefix("#EXT-X-BYTERANGE:"), let match = line.firstMatch(of: #/(\d+)@(\d+)/#),
                  let length = Int(match.1), let start = Int(match.2) else { return nil }
            return start + length
        }
        guard let bytes = ends.max() else { return nil }
        return File(url: file, bytes: bytes)
    }

    private static func address(_ text: String, at url: URL) -> URL? {
        URL(string: text, relativeTo: url).flatMap { appleURL($0.absoluteString) }
    }
}
