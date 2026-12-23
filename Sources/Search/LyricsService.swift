import Foundation
import Observation

/// Lyrics for the song that is playing (0.17.0, Phase 5 build 1).
///
/// Order: LRCLIB word sync, LRCLIB line sync, YouTube Music plain text, LRCLIB plain text, none
/// (`LyricsQuery.choose`). LRCLIB is asked first; YouTube only when LRCLIB has no timing.
/// Fetched when a song starts (`load(for:)`), so the view opens with them ready; one song at a
/// time, requests one after another (LRCLIB's rule), results kept on disk per video ID.
@MainActor
@Observable
final class LyricsService {
    enum Status: Equatable {
        case loading
        case loaded(Lyrics)
        case none
        /// Network or server trouble; tried again the next time the song starts, and without internet as
        /// soon as it is back (0.42.0).
        case failed(String)
    }

    /// The song the status belongs to.
    private(set) var videoID: String?
    private(set) var status: Status = .none
    /// The lyrics view was open when Now Playing closed: it opens on lyrics again (v2).
    var viewOpen = false

    @ObservationIgnored private let metrics: Metrics
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let lrclib = LRCLIBClient()
    @ObservationIgnored private let youtube = YTMusicLyrics()

    init(metrics: Metrics) { self.metrics = metrics }

    /// What the lyrics view did (0.17.2), into the debug section's lyrics log.
    func note(_ line: String) {
        metrics.recordLyrics("view: \(line)")
    }

    /// Starts fetching for `song` unless it is the song already loaded or loading.
    func load(for song: Song?) {
        guard let song else { return }
        // Same song: keep what is loaded or loading; only a failure is tried again.
        if song.videoID == videoID {
            if case .failed = status {} else { return }
        }
        task?.cancel()
        videoID = song.videoID
        if let cached = LyricsCache.read(song.videoID) {
            status = cached.map(Status.loaded) ?? .none
            metrics.recordLyrics("\(song.title): from cache, \(cached.map { "\($0.source.rawValue), \($0.lines.count) lines" } ?? "no lyrics")")
            task = nil
            return
        }
        status = .loading
        task = Task { [weak self, lrclib, youtube] in
            let outcome = await Self.fetch(song, lrclib: lrclib, youtube: youtube)
            guard !Task.isCancelled, let self, self.videoID == song.videoID else { return }
            self.task = nil
            self.metrics.recordLyrics(outcome.log)
            switch outcome.result {
            case let .success(lyrics):
                self.status = lyrics.map(Status.loaded) ?? .none
                LyricsCache.write(song.videoID, lyrics)
            case let .failure(message, isOffline):
                self.status = .failed(message)
                guard isOffline else { return }
                LoadAgain.shared.whenOnline("lyrics") { [weak self] in
                    // Another song since then: nothing to do (`load` leaves a loaded song alone too).
                    if let self, self.videoID == song.videoID { self.load(for: song) }
                }
            }
        }
    }

    private enum Outcome { case success(Lyrics?), failure(String, isOffline: Bool) }

    private nonisolated static func fetch(_ song: Song, lrclib: LRCLIBClient, youtube: YTMusicLyrics) async
        -> (result: Outcome, log: String) {
        let title = LyricsQuery.cleanTitle(song.title, artist: song.artist)
        let artist = LyricsQuery.primaryArtist(song.artist)
        var log = "\(song.title) -> \"\(title)\" by \"\(artist)\""
        if let d = song.durationSeconds { log += ", \(Int(d)) s" }

        var record: LRCLIBClient.Record?
        var lrclibFailed: String?
        do {
            let found = try await lrclib.find(title: title, artist: artist, fullArtist: song.artist,
                                              album: song.album, duration: song.durationSeconds)
            record = found.record
            log += "; LRCLIB: \(found.note)"
        } catch {
            lrclibFailed = error.localizedDescription
            log += "; LRCLIB failed: \(error.localizedDescription)"
        }
        if Task.isCancelled { return (.success(nil), log) }

        // Timed lyrics from LRCLIB: done, no YouTube request.
        if let record, let lyrics = LyricsQuery.choose(lyricsfile: record.lyricsfile, synced: record.syncedLyrics,
                                                         plain: nil, instrumental: record.instrumental,
                                                         youtubePlain: nil), lyrics.sync != .plain {
            return (.success(lyrics), log + "; using \(lyrics.source.rawValue), \(lyrics.lines.count) lines")
        }
        if record?.instrumental == true { return (.success(nil), log + "; instrumental") }

        var youtubeText: String?
        var youtubeFailed: String?
        do {
            let found = try await youtube.lyrics(videoID: song.videoID)
            youtubeText = found.text
            log += "; YouTube: \(found.note)"
        } catch {
            youtubeFailed = error.localizedDescription
            log += "; YouTube failed: \(error.localizedDescription)"
        }
        let lyrics = LyricsQuery.choose(lyricsfile: nil, synced: nil, plain: record?.plainLyrics,
                                        instrumental: false, youtubePlain: youtubeText)
        if let lyrics { return (.success(lyrics), log + "; using \(lyrics.source.rawValue), \(lyrics.lines.count) lines") }
        // Nothing found. Both failed, or one of them because the phone is offline: try again later.
        if let failed = lrclibFailed ?? youtubeFailed {
            let isOffline = await !Connectivity.isOnline()
            if isOffline || (lrclibFailed != nil && youtubeFailed != nil) {
                return (.failure(failed, isOffline: isOffline), log + "; no lyrics (failed\(isOffline ? ", offline" : ""))")
            }
        }
        return (.success(nil), log + "; no lyrics")
    }
}

/// LRCLIB (lrclib.net), no key. `GET /api/get` needs the duration within ±2 s; when it finds
/// nothing, `GET /api/search` with the full artist and the closest duration.
struct LRCLIBClient: Sendable {
    struct Record: Decodable, Sendable {
        let id: Int
        let trackName: String?
        let artistName: String?
        let duration: Double?
        let instrumental: Bool
        let hasWordSync: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
        let lyricsfile: String?
    }

    enum Failure: LocalizedError {
        case http(Int)
        var errorDescription: String? {
            switch self { case let .http(code): "HTTP \(code)" }
        }
    }

    private static let base = URL(string: "https://lrclib.net/api/")!
    /// LRCLIB asks every client to name itself with a link (docs, "Client identification").
    static let userAgent: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        return "MusicApp/\(version) (https://github.com/naturelvr/music-app)"
    }()

    func find(title: String, artist: String, fullArtist: String, album: String?, duration: Double?) async throws
        -> (record: Record?, note: String) {
        var items = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)]
        if let album, !album.isEmpty { items.append(URLQueryItem(name: "album_name", value: album)) }
        if let duration { items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
        let (data, status, ms) = try await get("get", items)
        if status == 200, let record = try? JSONDecoder().decode(Record.self, from: data) {
            return (record, "get \(ms) ms, id \(record.id), \(Self.describe(record))")
        }
        guard status == 404 else { throw Failure.http(status) }

        // Search: fuzzy names; keep the closest duration within 2 s (any, when the length is unknown).
        let (found, searchStatus, searchMs) = try await get(
            "search", [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: fullArtist)])
        guard searchStatus == 200 else { throw Failure.http(searchStatus) }
        let records = (try? JSONDecoder().decode([Record].self, from: found)) ?? []
        let usable = records.filter { $0.instrumental || $0.syncedLyrics != nil || $0.plainLyrics != nil }
        let pick: Record?
        if let duration {
            pick = usable.filter { abs(($0.duration ?? -100) - duration) <= 2 }
                .min { abs(($0.duration ?? 0) - duration) < abs(($1.duration ?? 0) - duration) }
        } else {
            pick = usable.first
        }
        let note = "get 404 \(ms) ms; search \(searchMs) ms, \(records.count) results"
        guard var pick else { return (nil, note + ", none within 2 s") }
        // Search results may leave out the Lyricsfile: fetch the record when it has word timing.
        if pick.hasWordSync == true, pick.lyricsfile == nil {
            let (full, fullStatus, _) = try await get("get/\(pick.id)", [])
            if fullStatus == 200, let record = try? JSONDecoder().decode(Record.self, from: full) { pick = record }
        }
        return (pick, note + ", id \(pick.id), \(Self.describe(pick))")
    }

    private static func describe(_ r: Record) -> String {
        if r.instrumental { return "instrumental" }
        let kinds = [r.hasWordSync == true ? "word" : nil, r.syncedLyrics != nil ? "line" : nil,
                     r.plainLyrics != nil ? "plain" : nil].compactMap { $0 }
        return kinds.isEmpty ? "empty" : kinds.joined(separator: "+")
    }

    /// One request; on 429 waits for Retry-After (plus up to 30 % jitter, at most 30 s) and tries once more.
    private func get(_ path: String, _ items: [URLQueryItem]) async throws -> (Data, Int, Int) {
        var url = Self.base.appending(path: path)
        if !items.isEmpty { url.append(queryItems: items) }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        for attempt in 0..<2 {
            let clock = ContinuousClock()
            let start = clock.now
            let (data, response) = try await URLSession.shared.data(for: request)
            let ms = Int((clock.now - start).milliseconds)
            let http = response as? HTTPURLResponse
            let status = http?.statusCode ?? 0
            if status == 429, attempt == 0 {
                let after = Double(http?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 5
                let wait = min(30, after * Double.random(in: 1...1.3))
                try await Task.sleep(for: .seconds(wait))
                continue
            }
            return (data, status, ms)
        }
        throw Failure.http(429)
    }
}

/// YouTube Music's lyrics (text only, from LyricFind and others): the `next` endpoint's
/// "Lyrics" tab gives a browse ID (`MPLY…`), and `browse` with it gives the text, as the
/// YouTube Music web app does (and ytmusicapi's `get_lyrics`). Same client as `YTMusicSearch`.
struct YTMusicLyrics: Sendable {
    private static let next = URL(string: "https://music.youtube.com/youtubei/v1/next?prettyPrint=false")!
    private static let browse = URL(string: "https://music.youtube.com/youtubei/v1/browse?prettyPrint=false")!

    func lyrics(videoID: String) async throws -> (text: String?, note: String) {
        let first = try await post(Self.next, ["videoId": videoID, "isAudioOnly": true])
        var tabs: [[String: Any]] = []
        YTMusicSearch.collect("tabRenderer", in: first.json, into: &tabs)
        let browseID = tabs.lazy.compactMap { tab -> String? in
            let endpoint = (tab["endpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any]
            let id = endpoint?["browseId"] as? String
            return id?.hasPrefix("MPLY") == true ? id : nil
        }.first
        guard let browseID else { return (nil, "next \(first.ms) ms, no lyrics tab (\(tabs.count) tabs)") }

        let second = try await post(Self.browse, ["browseId": browseID])
        var shelves: [[String: Any]] = []
        YTMusicSearch.collect("musicDescriptionShelfRenderer", in: second.json, into: &shelves)
        let runs = (shelves.first?["description"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
        let text = runs.compactMap { $0["text"] as? String }.joined()
        let note = "next \(first.ms) ms, browse \(second.ms) ms, \(text.isEmpty ? "no text" : "\(text.count) characters")"
        return (text.isEmpty ? nil : text, note)
    }

    private func post(_ url: URL, _ fields: [String: Any]) async throws -> (json: Any, ms: Int) {
        var body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB_REMIX",
                    "clientVersion": YTMusicSearch.clientVersion,
                    "hl": "en",
                    "gl": Locale.current.region?.identifier ?? "US",
                ],
            ],
        ]
        body.merge(fields) { _, new in new }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        let clock = ContinuousClock()
        let start = clock.now
        let (data, response) = try await URLSession.shared.data(for: request)
        let ms = Int((clock.now - start).milliseconds)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw LRCLIBClient.Failure.http(status) }
        return (try JSONSerialization.jsonObject(with: data), ms)
    }
}

/// Lyrics on disk, parsed: Caches/Lyrics-v<LyricsParsing.version>/<videoID>.json, so a change in
/// parsing never shows lyrics parsed the old way; older folders are deleted on first use.
/// "No lyrics" is kept for 7 days, then asked again.
enum LyricsCache {
    private struct Entry: Codable {
        let lyrics: Lyrics?
        let saved: Date
    }

    private static let noneLifetime: TimeInterval = 7 * 24 * 3600

    private static let folderName = "Lyrics-v\(LyricsParsing.version)"

    private static var folder: URL {
        _ = removedOld
        return URL.cachesDirectory.appending(path: folderName, directoryHint: .isDirectory)
    }

    /// Settings > Storage (0.23.0): the lyrics folder (sized and cleared by `AppCache`).
    static var cacheFolder: URL {
        URL.cachesDirectory.appending(path: folderName, directoryHint: .isDirectory)
    }

    /// Once per launch: the folders of older versions ("Lyrics", "Lyrics2", "Lyrics-v…").
    private static let removedOld: Void = {
        let manager = FileManager.default
        let names = (try? manager.contentsOfDirectory(atPath: URL.cachesDirectory.path())) ?? []
        for name in names where name.hasPrefix("Lyrics") && name != folderName {
            try? manager.removeItem(at: URL.cachesDirectory.appending(path: name, directoryHint: .isDirectory))
        }
    }()

    private static func file(_ videoID: String) -> URL {
        folder.appending(path: videoID.replacingOccurrences(of: "/", with: "_") + ".json")
    }

    /// nil: nothing cached (or an old "no lyrics"); .some(nil): cached "no lyrics".
    static func read(_ videoID: String) -> Lyrics?? {
        guard let data = try? Data(contentsOf: file(videoID)),
              let entry = try? JSONDecoder().decode(Entry.self, from: data) else { return nil }
        if entry.lyrics == nil, Date().timeIntervalSince(entry.saved) > noneLifetime { return nil }
        return .some(entry.lyrics)
    }

    static func write(_ videoID: String, _ lyrics: Lyrics?) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(Entry(lyrics: lyrics, saved: Date())) {
            try? data.write(to: file(videoID), options: .atomic)
        }
    }
}
