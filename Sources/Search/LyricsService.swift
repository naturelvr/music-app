import Foundation
import Observation

/// Lyrics for the song that is playing (0.17.0, Phase 5 build 1).
///
/// The sources are a list (0.48.0, Nikola): word by word from Better Lyrics, else from LRCLIB, else from
/// Lastwave. Only when none of them has it: line by line (LRCLIB's, as before), then plain text (YouTube
/// Music, LRCLIB). A word timing has to fit the song (`LyricsCheck`), or the next source is asked.
/// Fetched while the song before is playing (`comingUp`, 0.57.0), at the latest when a song starts
/// (`load(for:)`), so the view opens with them ready; one song at a
/// time, LRCLIB's requests one after another (its rule), results kept on disk per video ID.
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
    /// The song that is asked for before it is shown.
    @ObservationIgnored private var ahead: (videoID: String, task: Task<Fetched, Never>)?
    @ObservationIgnored private var coming: [Song] = []
    /// Asked for ahead, or found in the cache, since Vela was opened.
    @ObservationIgnored private var asked: Set<String> = []

    init(metrics: Metrics) { self.metrics = metrics }

    /// What the lyrics view did (0.17.2), into the debug section's lyrics log.
    func note(_ line: String) {
        metrics.recordLyrics("view: \(line)")
    }

    /// The next songs in their order (0.57.0), so that a skip or a song's end finds the lyrics there. During a mix the
    /// new song is the first of them: the old one is shown until it is over (0.48.0).
    func comingUp(_ songs: [Song]) {
        coming = songs
        fetchAhead()
    }

    /// The first one that isn't here yet, when nothing else is being asked for.
    private func fetchAhead() {
        guard ahead == nil, task == nil, !OfflineMode.shared.isOn else { return }
        for song in coming where song.videoID != videoID && !asked.contains(song.videoID) {
            if let cached = LyricsCache.read(song.videoID), !cached.isStale {
                asked.insert(song.videoID)
                continue
            }
            let work = Task(priority: .utility) { await Self.fetch(song) }
            ahead = (song.videoID, work)
            Task { [weak self] in
                let outcome = await work.value
                // Else it was stopped, or `load` waits for it.
                guard let self, self.ahead?.task == work else { return }
                self.ahead = nil
                self.metrics.recordLyrics("ahead: " + outcome.log)
                switch outcome.result {
                case let .success(lyrics, isFinal):
                    LyricsCache.write(song.videoID, lyrics, isFinal: isFinal)
                case .failure(_, isOffline: true):
                    // Again with the next change.
                    return
                case .failure:
                    break
                }
                self.asked.insert(song.videoID)
                self.fetchAhead()
            }
            return
        }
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
        let cached = LyricsCache.read(song.videoID)
        if let cached, !cached.isStale {
            status = cached.lyrics.map(Status.loaded) ?? .none
            metrics.recordLyrics("\(song.title): from cache, \(cached.lyrics.map { "\($0.source.rawValue), \($0.lines.count) lines" } ?? "no lyrics")")
            task = nil
            fetchAhead()
            return
        }
        status = .loading
        let prepared = ahead?.videoID == song.videoID ? ahead?.task : nil
        // This song comes first.
        if prepared == nil { ahead?.task.cancel() }
        ahead = nil
        task = Task { [weak self] in
            var outcome = await prepared?.value
            if outcome?.result.isFailure ?? true, !Task.isCancelled { outcome = await Self.fetch(song) }
            guard let outcome else { return }
            guard !Task.isCancelled, let self, self.videoID == song.videoID else { return }
            self.task = nil
            defer { self.fetchAhead() }
            self.metrics.recordLyrics(outcome.log)
            switch outcome.result {
            case let .success(lyrics, isFinal):
                self.status = lyrics.map(Status.loaded) ?? .none
                LyricsCache.write(song.videoID, lyrics, isFinal: isFinal)
            case let .failure(message, isOffline):
                // Kept from a time when a source didn't answer: better than nothing.
                if let old = cached?.lyrics {
                    self.status = .loaded(old)
                    return
                }
                self.status = .failed(message)
                guard isOffline else { return }
                LoadAgain.shared.whenOnline("lyrics") { [weak self] in
                    // Another song since then: nothing to do (`load` leaves a loaded song alone too).
                    if let self, self.videoID == song.videoID { self.load(for: song) }
                }
            }
        }
    }

    /// `isFinal` is false when a source that might have had better lyrics didn't answer.
    private enum Outcome: Sendable {
        case success(Lyrics?, isFinal: Bool), failure(String, isOffline: Bool)

        var isFailure: Bool { if case .failure = self { true } else { false } }
    }

    private typealias Fetched = (result: Outcome, log: String)

    private nonisolated static func fetch(_ song: Song) async -> Fetched {
        let wanted = LyricsQuery.Wanted(title: LyricsQuery.cleanTitle(song.title, artist: song.artist),
                                        artist: LyricsQuery.primaryArtist(song.artist), seconds: song.durationSeconds)
        var log = "\(song.title) -> \"\(wanted.title)\" by \"\(wanted.artist)\""
        if let d = wanted.seconds { log += ", \(Int(d)) s" }
        func using(_ lyrics: Lyrics, isFinal: Bool) -> (Outcome, String) {
            (.success(lyrics, isFinal: isFinal), log + "; using \(lyrics.source.rawValue), \(lyrics.lines.count) lines")
        }

        async let betterAnswer = answer { try await BetterLyricsClient().find(song, as: wanted) }
        let found = await answer { try await LRCLIBClient().find(wanted, fullArtist: song.artist, album: song.album) }
        log += "; LRCLIB\(found.note)"
        let record = found.value?.record
        if record?.instrumental == true { return (.success(nil, isFinal: true), log + "; instrumental") }
        let records = found.value?.all ?? []
        let check = LyricsCheck(song: wanted, synced: records.compactMap(\.syncedLyrics))

        // Word by word: Better Lyrics, LRCLIB, Lastwave.
        let better = await betterAnswer
        log += "; Better Lyrics\(better.note)"
        let betterLyrics = better.value.flatMap { LyricsQuery.timed($0.lines, word: .betterWord, line: .betterLine) }
        var isBetterRight = false
        if let betterLyrics {
            let fit = check.accepts(betterLyrics.lines, seconds: better.value?.seconds)
            isBetterRight = fit.isGood
            log += " \(betterLyrics.sync.rawValue), \(fit.note)"
            if fit.isGood, betterLyrics.sync == .word { return using(betterLyrics, isFinal: found.failure == nil) }
        }
        for record in records {
            guard let lyrics = LyricsQuery.choose(lyricsfile: record.lyricsfile, synced: nil, plain: nil, instrumental: false,
                                                  youtubePlain: nil) else { continue }
            let fit = check.accepts(lyrics.lines, seconds: record.duration)
            log += "; LRCLIB word \(record.id) \(fit.note)"
            if fit.isGood { return using(lyrics, isFinal: better.failure == nil) }
        }
        if Task.isCancelled { return (.success(nil, isFinal: false), log) }
        let lastwave = await answer { try await LastwaveClient().find(wanted, album: song.album) }
        log += "; Lastwave\(lastwave.note)"
        let lastwaveLyrics = lastwave.value.flatMap { LyricsQuery.timed($0.lyricLines, word: .lastwaveWord, line: .lastwaveLine) }
        var isLastwaveRight = false
        if let lastwaveLyrics {
            let fit = check.accepts(lastwaveLyrics.lines, seconds: lastwave.value?.seconds)
            isLastwaveRight = fit.isGood
            log += " \(lastwaveLyrics.sync.rawValue), \(fit.note)"
            if fit.isGood, lastwaveLyrics.sync == .word {
                return using(lastwaveLyrics, isFinal: found.failure == nil && better.failure == nil)
            }
        }

        // Nobody has it word by word: line by line, LRCLIB's as before.
        let isFinal = found.failure == nil && better.failure == nil && lastwave.failure == nil
        let synced = (record?.syncedLyrics).map { [$0] } ?? records.compactMap(\.syncedLyrics)
        for text in synced {
            if let lyrics = LyricsQuery.choose(lyricsfile: nil, synced: text, plain: nil, instrumental: false, youtubePlain: nil) {
                return using(lyrics, isFinal: isFinal)
            }
        }
        if let betterLyrics, isBetterRight { return using(betterLyrics, isFinal: isFinal) }
        if let lastwaveLyrics, isLastwaveRight { return using(lastwaveLyrics, isFinal: isFinal) }
        if Task.isCancelled { return (.success(nil, isFinal: false), log) }

        // Plain text.
        var youtubeText: String?
        var youtubeFailed: String?
        do {
            let found = try await YTMusicLyrics().lyrics(videoID: song.videoID)
            youtubeText = found.text
            log += "; YouTube: \(found.note)"
        } catch {
            youtubeFailed = error.localizedDescription
            log += "; YouTube failed: \(error.localizedDescription)"
        }
        if let lyrics = LyricsQuery.choose(lyricsfile: nil, synced: nil, plain: record?.plainLyrics, instrumental: false,
                                           youtubePlain: youtubeText) {
            return using(lyrics, isFinal: isFinal)
        }
        // Nothing found. Both failed, or one of them because the phone is offline: try again later.
        if let failed = found.failure ?? youtubeFailed {
            let isOffline = await !Connectivity.isOnline()
            if isOffline || (found.failure != nil && youtubeFailed != nil) {
                return (.failure(failed, isOffline: isOffline), log + "; no lyrics (failed\(isOffline ? ", offline" : ""))")
            }
        }
        return (.success(nil, isFinal: isFinal), log + "; no lyrics")
    }

    private struct Answer<Value: Sendable>: Sendable {
        var value: Value?
        /// The source had trouble; nil when it just doesn't have the song.
        var failure: String?
        /// For the debug log.
        var note: String
    }

    private nonisolated static func answer<Value: Sendable>(
        _ ask: @Sendable () async throws -> (value: Value?, note: String)) async -> Answer<Value> {
        do {
            let found = try await ask()
            return Answer(value: found.value, note: ": \(found.note)")
        } catch {
            return Answer(failure: error.localizedDescription, note: " failed: \(error.localizedDescription)")
        }
    }
}

/// LRCLIB (lrclib.net), no key. `GET /api/get` needs the duration within ±2 s. `GET /api/search` follows it
/// every time (0.48.0): the other entries of the song may have word timing, and say when its lines start.
struct LRCLIBClient: Sendable {
    struct Found: Sendable {
        /// The one to show line by line: `get`'s, else the closest in length.
        var record: Record?
        /// It and the other entries of the same song, the closest in length first.
        var all: [Record] = []
    }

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

    private static let base = URL(string: "https://lrclib.net/api/")!

    func find(_ song: LyricsQuery.Wanted, fullArtist: String, album: String?) async throws -> (value: Found?, note: String) {
        var items = [URLQueryItem(name: "track_name", value: song.title), URLQueryItem(name: "artist_name", value: song.artist)]
        if let album, !album.isEmpty { items.append(URLQueryItem(name: "album_name", value: album)) }
        if let seconds = song.seconds { items.append(URLQueryItem(name: "duration", value: String(Int(seconds.rounded())))) }
        let (data, status, ms) = try await get("get", items)
        var found = Found()
        var note = "get \(status) \(ms) ms"
        if status == 200, let record = try? JSONDecoder().decode(Record.self, from: data) {
            found = Found(record: record, all: [record])
            note += ", id \(record.id), \(Self.describe(record))"
            if record.instrumental { return (found, note) }
        } else if status != 404 {
            throw LyricsRequest.Failure.http(status)
        }

        // Search: fuzzy names, so only the same song counts.
        do {
            var (data, status, ms) = try await get("search", [URLQueryItem(name: "track_name", value: song.title),
                                                              URLQueryItem(name: "artist_name", value: song.artist)])
            guard status == 200 else { throw LyricsRequest.Failure.http(status) }
            var records = (try? JSONDecoder().decode([Record].self, from: data)) ?? []
            note += "; search \(ms) ms, \(records.count) results"
            if records.isEmpty, fullArtist != song.artist {
                (data, status, ms) = try await get("search", [URLQueryItem(name: "track_name", value: song.title),
                                                              URLQueryItem(name: "artist_name", value: fullArtist)])
                records = (try? JSONDecoder().decode([Record].self, from: data)) ?? []
                note += ", with all artists \(records.count)"
            }
            func distance(_ record: Record) -> Double {
                guard let wanted = song.seconds, let seconds = record.duration else { return 0 }
                return abs(seconds - wanted)
            }
            let same = records.filter { LyricsQuery.isSame(title: $0.trackName, artist: $0.artistName, seconds: $0.duration, as: song) }
                .sorted { distance($0) < distance($1) }
            note += ", \(same.count) of this song"
            if found.record == nil {
                found.record = same.first { $0.instrumental || $0.syncedLyrics != nil } ?? same.first { $0.plainLyrics != nil }
                if let record = found.record { note += ", id \(record.id), \(Self.describe(record))" }
            }
            let first = found.all.first?.id
            found.all += same.filter { $0.id != first }
        } catch {
            // The first answer is enough to go on.
            guard found.record != nil else { throw error }
            note += "; search failed: \(error.localizedDescription)"
        }
        // Search results may leave out the Lyricsfile: fetch the record when it has word timing.
        if let index = found.all.firstIndex(where: { $0.hasWordSync == true }), !found.all.contains(where: { $0.lyricsfile != nil }) {
            let (full, status, _) = try await get("get/\(found.all[index].id)", [])
            if status == 200, let record = try? JSONDecoder().decode(Record.self, from: full) { found.all[index] = record }
        }
        return (found, note)
    }

    private static func describe(_ r: Record) -> String {
        if r.instrumental { return "instrumental" }
        let kinds = [r.hasWordSync == true ? "word" : nil, r.syncedLyrics != nil ? "line" : nil,
                     r.plainLyrics != nil ? "plain" : nil].compactMap { $0 }
        return kinds.isEmpty ? "empty" : kinds.joined(separator: "+")
    }

    /// One request; on 429 waits for Retry-After (plus up to 30 % jitter, at most 30 s) and tries once more.
    private func get(_ path: String, _ items: [URLQueryItem]) async throws -> (data: Data, status: Int, ms: Int) {
        let url = Self.base.appending(path: path)
        let first = try await LyricsRequest.get(url, items)
        guard first.status == 429 else { return (first.data, first.status, first.ms) }
        try await Task.sleep(for: .seconds(min(30, (first.retryAfter ?? 5) * Double.random(in: 1...1.3))))
        let second = try await LyricsRequest.get(url, items)
        guard second.status != 429 else { throw LyricsRequest.Failure.http(429) }
        return (second.data, second.status, second.ms)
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
        guard status == 200 else { throw LyricsRequest.Failure.http(status) }
        return (try JSONSerialization.jsonObject(with: data), ms)
    }
}

/// Lyrics on disk, parsed: Caches/Lyrics-v<LyricsParsing.version>/<videoID>.json, so a change in
/// parsing never shows lyrics parsed the old way; older folders are deleted on first use.
/// "No lyrics" is kept for 7 days, then asked again; what was found while a better source didn't answer
/// (0.48.0) for a day.
enum LyricsCache {
    private struct Entry: Codable {
        let lyrics: Lyrics?
        let saved: Date
        let isFinal: Bool
    }

    private static let unsureLifetime: TimeInterval = 24 * 3600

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

    /// Nil: nothing cached. `lyrics` nil: there were none. Stale: time to ask again, but good enough offline.
    static func read(_ videoID: String) -> (lyrics: Lyrics?, isStale: Bool)? {
        guard let data = try? Data(contentsOf: file(videoID)),
              let entry = try? JSONDecoder().decode(Entry.self, from: data) else { return nil }
        let age = Date().timeIntervalSince(entry.saved)
        return (entry.lyrics, (entry.lyrics == nil && age > noneLifetime) || (!entry.isFinal && age > unsureLifetime))
    }

    static func write(_ videoID: String, _ lyrics: Lyrics?, isFinal: Bool) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(Entry(lyrics: lyrics, saved: Date(), isFinal: isFinal)) {
            try? data.write(to: file(videoID), options: .atomic)
        }
    }
}
