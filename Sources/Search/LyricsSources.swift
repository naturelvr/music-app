import Foundation

/// Better Lyrics (docs.betterlyrics.org, 0.48.0), no key. The most exact word timing of the three, but only for
/// songs somebody asked for before: 401 means it doesn't have this one.
struct BetterLyricsClient: Sendable {
    private struct Answer: Decodable {
        let ttml: String?
    }

    private static let url = URL(string: "https://api.betterlyrics.org/getLyrics")!

    /// First with the names as YouTube Music writes them: most songs are stored under these.
    func find(_ song: Song, as wanted: LyricsQuery.Wanted) async throws -> (value: LyricsTTML.File?, note: String) {
        let first = try await ask(title: song.title, artist: song.artist, song)
        guard first.value == nil, song.title != wanted.title || song.artist != wanted.artist else { return first }
        let second = try await ask(title: wanted.title, artist: wanted.artist, song)
        return (second.value, first.note + ", " + second.note)
    }

    private func ask(title: String, artist: String, _ song: Song) async throws -> (value: LyricsTTML.File?, note: String) {
        var items = [URLQueryItem(name: "s", value: title), URLQueryItem(name: "a", value: artist)]
        if let album = song.album, !album.isEmpty { items.append(URLQueryItem(name: "al", value: album)) }
        if let seconds = song.durationSeconds { items.append(URLQueryItem(name: "d", value: String(Int(seconds)))) }
        let answer = try await LyricsRequest.get(Self.url, items)
        let note = "\(answer.status) \(answer.ms) ms"
        switch answer.status {
        case 200:
            guard let ttml = (try? JSONDecoder().decode(Answer.self, from: answer.data))?.ttml,
                  let file = LyricsTTML.read(ttml) else { return (nil, note + ", not readable") }
            return (file, note)
        case 401, 404: return (nil, note)
        default: throw LyricsRequest.Failure.http(answer.status)
        }
    }
}

/// Lastwave Lyrics (clashgram.org/docs, 0.48.0), no key. For personal use, with its name and a link shown
/// ("Lyrics from …" below the last line).
struct LastwaveClient: Sendable {
    private static let url = URL(string: "https://clashgram.org/v1/lyrics")!

    func find(_ song: LyricsQuery.Wanted, album: String?) async throws -> (value: LastwaveAnswer?, note: String) {
        var items = [URLQueryItem(name: "title", value: song.title), URLQueryItem(name: "artist", value: song.artist)]
        if let album, !album.isEmpty { items.append(URLQueryItem(name: "album", value: album)) }
        if let seconds = song.seconds { items.append(URLQueryItem(name: "duration", value: String(Int(seconds)))) }
        let answer = try await LyricsRequest.get(Self.url, items)
        let note = "\(answer.status) \(answer.ms) ms"
        switch answer.status {
        case 200:
            guard let found = try? JSONDecoder().decode(LastwaveAnswer.self, from: answer.data) else { return (nil, note + ", not readable") }
            guard LyricsQuery.isSame(title: found.title, artist: found.artist, seconds: found.seconds, as: song) else {
                return (nil, note + ", another song (\"\(found.title ?? "?")\" by \"\(found.artist ?? "?")\")")
            }
            return (found, note)
        case 404: return (nil, note)
        default: throw LyricsRequest.Failure.http(answer.status)
        }
    }
}

/// One GET to a lyrics source.
enum LyricsRequest {
    enum Failure: LocalizedError {
        case http(Int)
        var errorDescription: String? {
            switch self { case let .http(code): "HTTP \(code)" }
        }
    }

    /// LRCLIB and Lastwave ask every app to name itself with a link.
    static let userAgent: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        return "MusicApp/\(version) (https://github.com/naturelvr/music-app)"
    }()

    static func get(_ url: URL, _ items: [URLQueryItem]) async throws -> (data: Data, status: Int, ms: Int, retryAfter: Double?) {
        var request = URLRequest(url: address(url, items), timeoutInterval: 8)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let start = ContinuousClock.now
        let (data, response) = try await URLSession.shared.data(for: request)
        let http = response as? HTTPURLResponse
        return (data, http?.statusCode ?? 0, Int((ContinuousClock.now - start).milliseconds),
                http?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init))
    }

    /// A plus stays a plus ("Pink + White"): servers read a bare one as a space.
    private static func address(_ url: URL, _ items: [URLQueryItem]) -> URL {
        guard !items.isEmpty, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.queryItems = items
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url ?? url
    }
}
