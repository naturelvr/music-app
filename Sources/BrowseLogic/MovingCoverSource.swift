import Foundation

/// The way from a song to its moving cover at Apple Music (0.46.0; by song and in parts since 0.47.0): search
/// page, album page, video. Not an official way: when Apple changes its pages nothing is found and the still
/// cover stays. Pure; tested on Ubuntu.
enum MovingCoverSource {
    /// What a song's cover is looked for with.
    struct Song: Hashable, Sendable {
        let title: String
        let artist: String
        let album: String?

        /// The same for every song of the album; nil without an album name.
        var albumKey: String? { MovingCoverSource.key(artist: artist, album: album) }

        /// The same for the song on every album. Nil for a live or acoustic recording that only the album's
        /// name tells: by its title it would be taken for the normal one.
        var songKey: String? {
            guard SameSong.key(title: title, artist: artist, album: album) == SameSong.key(title: title, artist: artist) else { return nil }
            return MovingCoverSource.key(artist: artist, title: title)
        }

        var albumTerm: String { SameSong.artistKey(artist) + " " + (album ?? "") }
        var songTerm: String { SameSong.artistKey(artist) + " " + HomeLayout.shortTitle(title) }
    }

    struct File: Equatable, Sendable {
        let url: URL
        let bytes: Int
        /// The first piece alone can be played: up to this byte, for this many seconds.
        let firstBytes: Int
        let firstSeconds: Double
    }

    /// An album in Apple's search answer.
    struct Album: Equatable, Sendable {
        let id: Int
        let page: URL
    }

    /// Sharp enough for the player; the next size up is twice the download.
    private static let width = 1078

    // MARK: Names

    static func key(artist: String, album: String?) -> String? {
        let name = words(album ?? "")
        let artist = words(SameSong.artistKey(artist))
        guard !name.isEmpty, !artist.isEmpty else { return nil }
        return artist.joined(separator: " ") + "\n" + name.joined(separator: " ")
    }

    private static func key(artist: String, title: String) -> String? {
        key(artist: artist, album: HomeLayout.shortTitle(title)).map { "song\n" + $0 }
    }

    static func isSameArtist(_ one: String, _ other: String) -> Bool {
        words(SameSong.artistKey(one)) == words(SameSong.artistKey(other))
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

    // MARK: Search page

    static func searchURL(_ term: String) -> URL? {
        var parts = URLComponents(string: "https://music.apple.com/us/search")
        parts?.queryItems = [URLQueryItem(name: "term", value: term)]
        // A plain "+" would arrive as a space.
        let query = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        parts?.percentEncodedQuery = query
        return parts?.url
    }

    /// The albums of that name by that artist, and the albums with that song by that artist, in Apple's
    /// order. Nil: not the page we know.
    static func albums(inSearch html: String, for song: Song) -> (named: [Album], withSong: [Album])? {
        guard let root = data(in: html) else { return nil }
        var named: [Album] = [], withSong: [Album] = []
        visit(root) { item in
            guard let title = item["title"] as? String, let what = item["contentDescriptor"] as? [String: Any],
                  let kind = what["kind"] as? String, let artist = artist(of: item),
                  let address = what["url"] as? String, let page = appleURL(address)?.removingQuery,
                  let id = Int(page.lastPathComponent) else { return }
            let album = Album(id: id, page: page)
            if kind == "album", let wanted = song.albumKey, key(artist: artist, album: title) == wanted, !named.contains(album) {
                named.append(album)
            }
            if kind == "song", let wanted = song.songKey, key(artist: artist, title: title) == wanted,
               !withSong.contains(where: { $0.id == id }) {
                withSong.append(album)
            }
        }
        return (named, withSong)
    }

    /// Search writes "Song · The Weeknd" below the title, other places link the artist.
    private static func artist(of item: [String: Any]) -> String? {
        if let links = item["subtitleLinks"] as? [[String: Any]], let name = links.first?["title"] as? String { return name }
        guard let line = item["subtitle"] as? String, let dot = line.firstIndex(of: "·") else { return nil }
        return line[line.index(after: dot)...].trimmingCharacters(in: .whitespaces)
    }

    // MARK: Album page

    static func pageURL(albumID: Int) -> URL? {
        URL(string: "https://music.apple.com/us/album/\(albumID)")
    }

    enum Page: Equatable, Sendable {
        /// The upright video's playlist, and whose album it is: "Various Artists" for a compilation.
        case video(URL, artist: String?)
        case still
        /// Not the page we know.
        case unknown
    }

    static func page(_ html: String) -> Page {
        guard let root = data(in: html) else { return .unknown }
        var found: Page?
        visit(root) { item in
            guard found == nil, let artwork = item["tallVideoArtwork"] else { return }
            var videos: [Any] = []
            collect("video", in: artwork, into: &videos)
            guard let video = videos.lazy.compactMap({ $0 as? String }).compactMap(appleURL).first else { return }
            found = .video(video, artist: artist(of: item))
        }
        return found ?? .still
    }

    /// What Apple's pages carry along for their own scripts.
    private static func data(in html: String) -> Any? {
        guard let id = html.range(of: "serialized-server-data"),
              let open = html.range(of: ">", range: id.upperBound..<html.endIndex),
              let close = html.range(of: "</script>", range: open.upperBound..<html.endIndex) else { return nil }
        return try? JSONSerialization.jsonObject(with: Data(html[open.upperBound..<close.lowerBound].utf8))
    }

    /// Every object on the page, always in the same order.
    private static func visit(_ node: Any, _ look: ([String: Any]) -> Void) {
        if let object = node as? [String: Any] {
            look(object)
            for name in object.keys.sorted() { visit(object[name] as Any, look) }
        } else if let list = node as? [Any] {
            for value in list { visit(value, look) }
        }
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
        let pieces = lines.compactMap { line -> Int? in
            guard line.hasPrefix("#EXT-X-BYTERANGE:"), let match = line.firstMatch(of: #/(\d+)@(\d+)/#),
                  let length = Int(match.1), let start = Int(match.2) else { return nil }
            return start + length
        }
        let seconds = lines.compactMap { $0.firstMatch(of: #/^#EXTINF:([\d.]+)/#).flatMap { Double($0.1) } }
        guard let bytes = pieces.max(), let first = pieces.first, let long = seconds.first, long > 0 else { return nil }
        return File(url: file, bytes: bytes, firstBytes: first, firstSeconds: long)
    }

    private static func address(_ text: String, at url: URL) -> URL? {
        URL(string: text, relativeTo: url).flatMap { appleURL($0.absoluteString) }
    }
}

private extension URL {
    var removingQuery: URL? {
        var parts = URLComponents(url: self, resolvingAgainstBaseURL: false)
        parts?.query = nil
        return parts?.url
    }
}
