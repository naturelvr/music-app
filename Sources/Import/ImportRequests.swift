import Foundation

/// What Import asks the services and YouTube Music for (0.49.0). No sign-in anywhere.
enum ImportRequests {
    enum Problem: Error, Equatable {
        case offline
        /// Private, deleted, or an old link.
        case notThere
        /// Not a link of a playlist.
        case notAPlaylist
        /// The service didn't answer, or its page looks different than it did.
        case noAnswer
    }

    /// A playlist behind a link.
    struct Found: Sendable {
        var service: ImportService
        var playlist: ServicePlaylist
        /// YouTube's lists name the exact songs, by video id.
        var known: [String: ImportCandidate] = [:]
        /// Songs YouTube counts but doesn't list any more.
        var goneSongs = 0
    }

    static func playlist(_ text: String) async throws(Problem) -> Found {
        do {
            if let id = youtubeList(in: text) { return try await youtube(id) }
            guard let link = ImportLink(text) else { throw Problem.notAPlaylist }
            return try await playlist(link, isFirst: true)
        } catch let problem as Problem {
            throw problem
        } catch ServicePages.Problem.notThere {
            throw .notThere
        } catch SearchError.offline {
            throw .offline
        } catch is BrowseParseError {
            // YouTube answers with an empty page when a list is private or doesn't exist.
            throw .notThere
        } catch SearchError.http(status: 400...404, _) {
            throw .notThere
        } catch {
            throw .noAnswer
        }
    }

    private static func playlist(_ link: ImportLink, isFirst: Bool) async throws -> Found {
        switch link {
        case let .spotify(id):
            guard let address = ServicePages.spotifyAddress(id) else { throw Problem.notAPlaylist }
            var playlist = try ServicePages.spotifyPlaylist(try await page(address).data)
            if playlist.isCut, let full = ServicePages.spotifyFullAddress(id), let page = try? await page(full).data {
                playlist.total = ServicePages.spotifyTotal(page, id: id)
                if let total = playlist.total, total <= ServicePages.spotifyLimit { playlist.isCut = false }
            }
            return Found(service: .spotify, playlist: playlist)
        case let .apple(address):
            return Found(service: .apple, playlist: try ServicePages.applePlaylist(try await page(address).data))
        case let .short(address):
            let (data, end) = try await page(address)
            var next = ImportLink(end.absoluteString)
            if case .spotify? = next {} else { next = ServicePages.spotifyLink(in: data) }
            guard isFirst, let next, case .spotify = next else { throw Problem.notAPlaylist }
            return try await playlist(next, isFirst: false)
        case .other:
            throw Problem.notAPlaylist
        }
    }

    // MARK: YouTube Music

    /// The list in a YouTube link, also when it is a song's link that was opened from a playlist.
    private static func youtubeList(in text: String) -> String? {
        switch PastedLink(text) {
        case let .playlist(id)?: return id
        case let .albumList(id)?: return "VL" + id
        case .video?:
            for word in text.split(whereSeparator: \.isWhitespace) {
                let list = URLComponents(string: String(word))?.queryItems?.first { $0.name == "list" }?.value
                if let list, case let .playlist(id)? = PastedLink("https://music.youtube.com/playlist?list=" + list) { return id }
            }
            return nil
        default: return nil
        }
    }

    private static func youtube(_ id: String) async throws -> Found {
        let first = try await YTMusicBrowse.importPlaylist(id)
        var rows = first.rows
        var token = first.page.continuation
        // 100 songs a page; YouTube allows 5,000 in a playlist.
        while let next = token, rows.count < 10_000 {
            let more = try await YTMusicBrowse.importPlaylistMore(next)
            rows += more.rows
            token = more.rows.isEmpty ? nil : more.continuation
        }
        var found = Found(service: .youtube, playlist: ServicePlaylist(name: first.page.title, songs: []))
        for row in rows where row.kind != .episode {
            var song = ImportSong(title: row.track.title, artist: row.track.artist, album: row.track.album,
                                  isExplicit: row.track.isExplicit)
            let candidate = ImportCandidate(row)
            song.seconds = candidate.seconds
            if !row.isGone {
                song.videoID = candidate.videoID
                found.known[candidate.videoID] = candidate
            }
            found.playlist.songs.append(song)
        }
        guard !rows.isEmpty else { throw Problem.notThere }
        found.goneSongs = max(0, (first.page.trackCount ?? 0) - rows.count)
        return found
    }

    /// Songs of a file that names only their ids.
    static func songs(_ videoIDs: [String]) async throws -> [String: ImportCandidate] {
        try await YTMusicBrowse.songs(videoIDs).mapValues { ImportCandidate($0) }
    }

    // MARK: Finding a song

    /// The song on YouTube Music: one if sure, up to three to choose from, or none.
    static func find(_ song: ImportSong) async throws -> [ImportChoice] {
        let judge = ImportMatch.Judge(song)
        var ranked: [ImportMatch.Ranked] = []
        for query in ImportMatch.queries(for: song) {
            let rows = try await YTMusicSearch().filtered(query.text, inVideos: query.inVideos)
            ranked += rows.enumerated().compactMap { place, row in judge.ranked(ImportCandidate(row), place: place) }
            let choices = ImportMatch.choices(ranked, for: song)
            if let first = choices.first, first.doubt == nil { return choices }
        }
        return ImportMatch.choices(ranked, for: song)
    }

    /// Spotify's files leave out how long a song is; its page knows. Nil when the page doesn't answer.
    static func spotifySong(_ id: String) async -> (seconds: Double?, isExplicit: Bool?)? {
        guard let address = ServicePages.spotifySongAddress(id) else { return nil }
        for _ in 0..<2 {
            if let page = try? await page(address).data, let song = try? ServicePages.spotifySong(page) { return song }
        }
        return nil
    }

    // MARK: A service's page

    /// No cookies kept, nothing stored.
    private static let session = URLSession(configuration: .ephemeral)
    /// The pages are read as Safari on the iPhone gets them.
    private static let safari = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 "
        + "(KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1"

    private static func page(_ address: URL) async throws -> (data: Data, address: URL) {
        var request = URLRequest(url: address, timeoutInterval: 15)
        request.setValue(safari, forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw await YTMusicSearch.networkFailure(error)
        }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return (data, response.url ?? address)
        case 404, 410: throw Problem.notThere
        default: throw Problem.noAnswer
        }
    }
}

extension ImportCandidate {
    init(_ row: TypedTrack) {
        let track = row.track
        self.init(videoID: track.videoID, title: track.title, artist: track.artist, album: track.album,
                  duration: track.duration, artworkURL: track.artworkURL, isExplicit: track.isExplicit,
                  kind: row.kind == .song ? .song : row.kind == .officialVideo ? .officialVideo : .video,
                  artistID: track.artistID, albumID: track.albumID)
    }

    var song: Song {
        Song(videoID: videoID, title: title, artist: artist, album: album, duration: duration,
             artworkURL: artworkURL.flatMap(URL.init(string:)), isExplicit: isExplicit, isVideo: isVideo,
             artistID: artistID, albumID: albumID)
    }
}
