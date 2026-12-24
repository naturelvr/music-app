import AVFoundation
import UIKit

/// An album's moving cover on the phone.
struct MovingCover: Equatable, Sendable {
    let albumID: Int
    let info: MovingCoverInfo
    fileprivate let folder: URL
    /// Only the video's first seconds, shown until all of it is there (0.47.0). Without blurred copies.
    var isStart = false

    var video: URL { folder.appending(path: MovingCovers.videoName) }

    /// The blurred copy for behind lyrics and queue; nil for Still. Off the main thread.
    func frames(for style: MovingCoverStyle) async -> MovingFrames? {
        let count: Int
        let file: URL
        switch style {
        case .soft:
            count = info.softCount
            file = folder.appending(path: Self.softName)
        case .vivid:
            count = info.vividCount
            file = folder.appending(path: Self.vividName)
        case .still:
            return nil
        }
        return await Task.detached(priority: .userInitiated) { [info] in
            (try? Data(contentsOf: file)).flatMap {
                MovingFrames(data: $0, width: info.width, height: info.height, count: count, duration: info.duration)
            }
        }.value
    }

    fileprivate static let softName = "soft.rgb"
    fileprivate static let vividName = "vivid.rgb"
}

/// Moving album covers from Apple Music (0.46.0): found by album or by song (`MovingCoverSource`), loaded on
/// Wi-Fi and mobile data, one folder per album. In three steps (0.47.0): `find` only asks which album has one,
/// `start` loads the first seconds, `whole` the rest. The lock screen only needs the `video` (0.48.0). Without a
/// match, or when anything fails, the still cover stays. In Caches: iOS may remove them when the phone runs low
/// on space.
actor MovingCovers {
    static let shared = MovingCovers()

    struct Answer: Sendable {
        var cover: MovingCover?
        /// For the log; nil when there was nothing to do.
        var note: String?
    }

    struct Found: Sendable {
        /// The album that has a moving cover for the song.
        var albumID: Int?
        var note: String?
    }

    static let folder = URL.cachesDirectory.appending(path: "MovingCovers", directoryHint: .isDirectory)
    private static let indexFile = folder.appending(path: "index.json", directoryHint: .notDirectory)
    /// A file's modification date is when the cover was last shown.
    private static let infoName = "info.json"
    fileprivate static let videoName = "cover.mp4"
    /// The video's first picture, for the lock screen (0.48.0).
    private static let pictureName = "first.jpg"
    private static let maxBytes = 60_000_000
    /// Albums that are asked for a moving cover: with the same name, and with the same song.
    private static let maxNamed = 3
    private static let maxWithSong = 5
    /// Per album or song and app start.
    private static let maxFailures = 2
    /// Apple asked for a break.
    private static let pause: Duration = .seconds(60)
    /// First parts that stay: the shown one's and the next one's.
    private static let maxStarts = 3
    /// Copies in the making: the same two.
    private static let maxMaking = 2

    private struct Entry: Codable {
        /// Nil: this album, or this song on any album, has no moving cover.
        let albumID: Int?
        let asked: Date
    }

    private struct Failed: LocalizedError {
        let errorDescription: String?
    }

    /// "Too many requests". Nobody's fault, so it isn't counted.
    private struct Refused: LocalizedError {
        var errorDescription: String? { "Apple asked for a break" }
    }

    struct Video: Sendable {
        var file: URL?
        var note: String?
    }

    private struct Start: Sendable {
        let cover: MovingCover
        let file: MovingCoverSource.File
    }

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieAcceptPolicy = .never
        configuration.timeoutIntervalForRequest = 20
        configuration.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0"]
        return URLSession(configuration: configuration)
    }()
    /// By `albumKey` and `songKey` of `MovingCoverSource.Song`; read from disk on first use.
    private lazy var index: [String: Entry] = (try? Data(contentsOf: Self.indexFile))
        .flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    private var searches: [MovingCoverSource.Song: Task<Found, Never>] = [:]
    /// The videos' addresses, by album.
    private var playlists: [Int: URL] = [:]
    /// The newest last.
    private var starts: [(id: Int, task: Task<Start, any Error>)] = []
    private var videos: [Int: Task<Video, any Error>] = [:]
    private var wholes: [Int: Task<Answer, Never>] = [:]
    /// Albums whose copies are being made, the newest last.
    private var making: [Int] = []
    private var failures: [String: Int] = [:]
    private var quietUntil: ContinuousClock.Instant?

    /// Without any request.
    func saved(_ song: MovingCoverSource.Song) -> MovingCover? {
        guard case let .album(id) = known(song), let cover = Self.cover(id) else { return nil }
        let info = Self.place(id).appending(path: Self.infoName)
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: info.path(percentEncoded: false))
        return cover
    }

    // MARK: 1. Which album

    /// Asks Apple Music which album has a moving cover for the song. Only small answers. Goes on also when
    /// nobody waits for it any longer, as do the other two steps.
    func find(_ song: MovingCoverSource.Song) async -> Found {
        switch known(song) {
        case let .album(id): return Found(albumID: id)
        case .none: return Found()
        case .unknown: break
        }
        guard mayAsk(name(song)) else { return Found() }
        let isOnline = await Connectivity.isOnline()
        if let running = searches[song] { return Found(albumID: await running.value.albumID) }
        guard isOnline else { return Found() }
        let task = Task(priority: .userInitiated) { await search(song) }
        searches[song] = task
        let found = await task.value
        if searches[song] == task { searches[song] = nil }
        return found
    }

    private enum Known { case album(Int), none, unknown }

    private func known(_ song: MovingCoverSource.Song) -> Known {
        let keys = [song.albumKey, song.songKey].compactMap(\.self)
        for key in keys { if let id = index[key]?.albumID { return .album(id) } }
        return keys.allSatisfy(isKnownStill) ? .none : .unknown
    }

    private func isKnownStill(_ key: String) -> Bool {
        guard let entry = index[key], entry.albumID == nil else { return false }
        return Date().timeIntervalSince(entry.asked) < MovingCoverRules.noneKeptFor
    }

    private func search(_ song: MovingCoverSource.Song) async -> Found {
        let start = ContinuousClock.now
        do {
            let byAlbum = song.albumKey.map { !isKnownStill($0) } ?? false
            // Both at once: most covers are found by the song.
            async let first = albums(byAlbum ? song.albumTerm : nil, for: song)
            async let second = albums(song.songKey == nil ? nil : song.songTerm, for: song)
            var tried = 0
            if let key = song.albumKey, let found = try await first?.named {
                tried += found.count
                let id = try await firstMoving(found.prefix(Self.maxNamed), of: song)
                try Task.checkCancellation()
                remember(key, id)
                if let id { return Found(albumID: id, note: "\(name(song)): album \(id), found in \(Self.took(since: start))") }
            }
            if let key = song.songKey, let found = try await second?.withSong {
                tried += found.count
                let id = try await firstMoving(found.prefix(Self.maxWithSong), of: song)
                try Task.checkCancellation()
                remember(key, id)
                if let id { return Found(albumID: id, note: "\(name(song)): album \(id), found by the song in \(Self.took(since: start))") }
            }
            return Found(note: "\(name(song)): none (\(tried) albums match), \(Self.took(since: start))")
        } catch {
            return Found(note: failed(name(song), error))
        }
    }

    /// Nil: nothing to search for.
    private func albums(_ term: String?, for song: MovingCoverSource.Song) async throws
        -> (named: [MovingCoverSource.Album], withSong: [MovingCoverSource.Album])? {
        guard let term else { return nil }
        guard let found = MovingCoverSource.albums(inSearch: try await text(MovingCoverSource.searchURL(term)), for: song) else {
            throw Failed(errorDescription: "the search page isn't readable")
        }
        return found
    }

    /// The first of these albums that has a moving cover and is by the same artist, not a compilation.
    private func firstMoving(_ albums: ArraySlice<MovingCoverSource.Album>, of song: MovingCoverSource.Song) async throws -> Int? {
        let albums = Array(albums)
        return try await withThrowingTaskGroup(of: (Int, Result<MovingCoverSource.Page, any Error>).self) { group in
            for (place, album) in albums.enumerated() {
                group.addTask {
                    do {
                        return (place, .success(MovingCoverSource.page(try await self.text(album.page))))
                    } catch {
                        return (place, .failure(error))
                    }
                }
            }
            var pages: [Int: Result<MovingCoverSource.Page, any Error>] = [:]
            var next = 0
            for try await (place, page) in group {
                pages[place] = page
                // In Apple's order, whichever page comes first.
                while let page = pages[next] {
                    let id = albums[next].id
                    next += 1
                    switch try page.get() {
                    case let .video(playlist, artist):
                        guard let artist, MovingCoverSource.isSameArtist(artist, song.artist) else { continue }
                        playlists[id] = playlist
                        group.cancelAll()
                        return id
                    case .still: continue
                    case .unknown: throw Failed(errorDescription: "the page of album \(id) isn't readable")
                    }
                }
            }
            return nil
        }
    }

    // MARK: 2. The first seconds

    /// The video's first seconds, as soon as they are there. Nil: it didn't work, or all of it is saved already.
    func start(_ id: Int) async -> Answer {
        if Self.cover(id) != nil { return Answer() }
        let began = ContinuousClock.now
        let isNew = !starts.contains { $0.id == id }
        guard let task = await startTask(id) else { return Answer() }
        do {
            let start = try await task.value
            return Answer(cover: start.cover, note: isNew ? "Moving cover \(id): first \(String(format: "%.1f", start.file.firstSeconds)) s, "
                + "\(start.file.firstBytes / 1024) KB in \(Self.took(since: began))" : nil)
        } catch {
            starts.removeAll { $0.id == id }
            return Answer(note: isNew ? failed("Moving cover \(id)", error) : nil)
        }
    }

    private func startTask(_ id: Int) async -> Task<Start, any Error>? {
        if let running = starts.first(where: { $0.id == id }) { return running.task }
        guard mayAsk("Moving cover \(id)"), await Connectivity.isOnline() else { return nil }
        if let running = starts.first(where: { $0.id == id }) { return running.task }
        let task = Task(priority: .userInitiated) { try await loadStart(id) }
        starts.append((id, task))
        while starts.count > Self.maxStarts, let old = starts.firstIndex(where: { videos[$0.id] == nil && $0.id != id }) {
            starts[old].task.cancel()
            try? FileManager.default.removeItem(at: Self.startPlace(starts[old].id))
            starts.remove(at: old)
        }
        return task
    }

    private func loadStart(_ id: Int) async throws -> Start {
        if let free = await SavedSongs.freeSpace(), free < SavedSongs.freeSpaceKept {
            throw Failed(errorDescription: "the phone is almost full")
        }
        let playlist = try await self.playlist(id)
        guard let variant = MovingCoverSource.variant(in: try await text(playlist), at: playlist),
              let file = MovingCoverSource.file(in: try await text(variant), at: variant) else {
            throw Failed(errorDescription: "the video list of album \(id) isn't readable")
        }
        guard file.bytes <= Self.maxBytes else { throw Failed(errorDescription: "the video is too large") }
        let data = try await part(of: file, from: 0, to: file.firstBytes)
        try Task.checkCancellation()
        let folder = Self.startPlace(id)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let video = folder.appending(path: Self.videoName, directoryHint: .notDirectory)
        try data.write(to: video)
        let info = try await MovingCoverMaker.info(ofStart: video, seconds: file.firstSeconds)
        return Start(cover: MovingCover(albumID: id, info: info, folder: folder, isStart: true), file: file)
    }

    private func playlist(_ id: Int) async throws -> URL {
        if let known = playlists[id] { return known }
        // Known from an earlier start of the app.
        switch MovingCoverSource.page(try await text(MovingCoverSource.pageURL(albumID: id))) {
        case let .video(url, _):
            playlists[id] = url
            return url
        case .still, .unknown: throw Failed(errorDescription: "the page of album \(id) has no video any more")
        }
    }

    // MARK: 3. All of it

    /// The whole video alone, saved on the phone (0.48.0). Works with the phone locked, when iOS lets no app
    /// read its pictures.
    func video(_ id: Int) async -> Video {
        if let file = Self.savedVideo(id) { return Video(file: file) }
        let isNew = videos[id] == nil
        guard let task = await videoTask(id) else { return Video() }
        do {
            let video = try await task.value
            return Video(file: video.file, note: isNew ? video.note : nil)
        } catch {
            return Video(note: isNew ? failed("Moving cover \(id)", error) : nil)
        }
    }

    private func videoTask(_ id: Int) async -> Task<Video, any Error>? {
        if let running = videos[id] { return running }
        guard let start = await startTask(id) else { return nil }
        if let running = videos[id] { return running }
        let task = Task(priority: .utility) { try await loadVideo(id, start) }
        videos[id] = task
        Task {
            _ = await task.result
            if videos[id] == task { videos[id] = nil }
        }
        return task
    }

    private func loadVideo(_ id: Int, _ start: Task<Start, any Error>) async throws -> Video {
        let began = ContinuousClock.now
        do {
            let start = try await start.value
            let file = start.file
            let manager = FileManager.default
            let loading = URL.temporaryDirectory.appending(path: "MovingCover-\(UUID().uuidString).mp4", directoryHint: .notDirectory)
            defer { try? manager.removeItem(at: loading) }
            // Nothing is loaded twice: the first part, then the rest.
            try manager.copyItem(at: start.cover.video, to: loading)
            if file.bytes > file.firstBytes {
                let rest = try await part(of: file, from: file.firstBytes, to: file.bytes)
                let handle = try FileHandle(forWritingTo: loading)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: rest)
            }
            try Task.checkCancellation()
            let place = Self.place(id)
            try? manager.removeItem(at: place)
            try manager.createDirectory(at: place, withIntermediateDirectories: true)
            let video = place.appending(path: Self.videoName, directoryHint: .notDirectory)
            try manager.moveItem(at: loading, to: video)
            let removed = tidy(keeping: id)
            return Video(file: video, note: "Moving cover \(id): \(file.bytes / 1024) KB, rest loaded in \(Self.took(since: began))"
                + (removed.isEmpty ? "" : ", \(removed.count) old ones removed"))
        } catch {
            starts.removeAll { $0.id == id }
            throw error
        }
    }

    /// The first picture of a cover whose video, or its first part, is there. Nil when it can't be read, as
    /// may happen with the phone locked.
    func firstPicture(_ id: Int) async -> UIImage? {
        let file = Self.place(id).appending(path: Self.pictureName, directoryHint: .notDirectory)
        if let data = try? Data(contentsOf: file), let saved = UIImage(data: data) { return saved }
        let whole = Self.savedVideo(id)
        let begun = Self.startPlace(id).appending(path: Self.videoName, directoryHint: .notDirectory)
        guard let picture = await MovingCoverMaker.firstPicture(of: whole ?? begun) else { return nil }
        if whole != nil { try? picture.jpegData(compressionQuality: 0.9)?.write(to: file, options: .atomic) }
        return picture
    }

    /// The whole video with its blurred copies, saved on the phone.
    func whole(_ id: Int) async -> Answer {
        if let cover = Self.cover(id) { return Answer(cover: cover) }
        if let running = wholes[id] { return Answer(cover: await running.value.cover) }
        var video: Task<Video, any Error>?
        if Self.savedVideo(id) == nil {
            video = await videoTask(id)
            guard video != nil else { return Answer() }
            if let running = wholes[id] { return Answer(cover: await running.value.cover) }
        }
        let task = Task(priority: .utility) { await finish(id, video) }
        wholes[id] = task
        making.append(id)
        // Those skipped meanwhile are made when they play again.
        while making.count > Self.maxMaking { wholes.removeValue(forKey: making.removeFirst())?.cancel() }
        let answer = await task.value
        if wholes[id] == task {
            wholes[id] = nil
            making.removeAll { $0 == id }
        }
        return answer
    }

    private func finish(_ id: Int, _ video: Task<Video, any Error>?) async -> Answer {
        let began = ContinuousClock.now
        do {
            let loaded = try await video?.value
            guard let file = loaded?.file ?? Self.savedVideo(id) else { throw Failed(errorDescription: "the video is gone") }
            let made = try await MovingCoverMaker.make(from: file)
            try Task.checkCancellation()
            let folder = Self.place(id)
            try made.soft.write(to: folder.appending(path: MovingCover.softName))
            try made.vivid.write(to: folder.appending(path: MovingCover.vividName))
            // Last: with it the cover counts as complete.
            try JSONEncoder().encode(made.info).write(to: folder.appending(path: Self.infoName), options: .atomic)
            return Answer(cover: Self.cover(id), note: (loaded?.note ?? "Moving cover \(id)") + ", ready after \(Self.took(since: began))")
        } catch {
            return Answer(note: failed("Moving cover \(id)", error))
        }
    }

    // MARK: Around them

    /// The setting was switched off.
    func stopLoading() {
        searches.values.forEach { $0.cancel() }
        starts.forEach { $0.task.cancel() }
        videos.values.forEach { $0.cancel() }
        wholes.values.forEach { $0.cancel() }
        searches = [:]
        starts = []
        videos = [:]
        wholes = [:]
        making = []
    }

    func clear() {
        stopLoading()
        index = [:]
        failures = [:]
        try? FileManager.default.removeItem(at: Self.folder)
    }

    private func name(_ song: MovingCoverSource.Song) -> String {
        "Moving cover for \"\(song.title)\" by \(song.artist)"
    }

    private func mayAsk(_ name: String) -> Bool {
        if let quietUntil, ContinuousClock.now < quietUntil { return false }
        return failures[name, default: 0] < Self.maxFailures
    }

    /// Notes the failure; the line for the log, nil if it was only stopped.
    private func failed(_ name: String, _ error: any Error) -> String? {
        if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled { return nil }
        if error is Refused {
            quietUntil = .now + Self.pause
        } else if !(error is URLError), (error as? AVError)?.code != .operationInterrupted {
            // A weak connection or a locked phone isn't the album's fault: it may try again.
            failures[name, default: 0] += 1
        }
        return "\(name) failed: \(error.localizedDescription)"
    }

    private static func took(since start: ContinuousClock.Instant) -> String {
        (ContinuousClock.now - start).formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1)))
    }

    private func text(_ url: URL?) async throws -> String {
        guard let url else { throw Failed(errorDescription: "no address") }
        let (data, response) = try await session.data(from: url)
        try Self.check(response, wanted: 200)
        return String(decoding: data, as: UTF8.self)
    }

    private func part(of file: MovingCoverSource.File, from start: Int, to end: Int) async throws -> Data {
        var request = URLRequest(url: file.url)
        request.setValue("bytes=\(start)-\(end - 1)", forHTTPHeaderField: "Range")
        let (data, response) = try await session.data(for: request)
        try Self.check(response, wanted: 206)
        guard data.count == end - start else { throw Failed(errorDescription: "\(data.count) bytes instead of \(end - start)") }
        return data
    }

    private static func check(_ response: URLResponse, wanted: Int) throws {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 403 || status == 429 { throw Refused() }
        guard status == wanted else { throw Failed(errorDescription: "HTTP \(status) from \(response.url?.host() ?? "?")") }
    }

    // MARK: On disk

    private static func place(_ id: Int) -> URL {
        folder.appending(path: String(id), directoryHint: .isDirectory)
    }

    private static func startPlace(_ id: Int) -> URL {
        URL.temporaryDirectory.appending(path: "MovingCoverStart-\(id)", directoryHint: .isDirectory)
    }

    private static func cover(_ id: Int) -> MovingCover? {
        let folder = place(id)
        guard let data = try? Data(contentsOf: folder.appending(path: infoName)),
              let info = try? JSONDecoder().decode(MovingCoverInfo.self, from: data),
              info.version == MovingCoverInfo.currentVersion else { return nil }
        return savedVideo(id) == nil ? nil : MovingCover(albumID: id, info: info, folder: folder)
    }

    /// The whole video; its blurred copies may still be missing.
    private static func savedVideo(_ id: Int) -> URL? {
        let file = place(id).appending(path: videoName, directoryHint: .notDirectory)
        return FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) ? file : nil
    }

    private func remember(_ key: String, _ id: Int?) {
        index[key] = Entry(albumID: id, asked: Date())
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(index).write(to: Self.indexFile, options: .atomic)
    }

    private func tidy(keeping id: Int) -> [Int] {
        let manager = FileManager.default
        let folders = (try? manager.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        let saved = folders.compactMap { folder -> MovingCoverRules.Saved? in
            guard let id = Int(folder.lastPathComponent) else { return nil }
            let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
            let files = (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []
            let bytes = files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: keys).fileSize) ?? 0) }
            let info = files.first { $0.lastPathComponent == Self.infoName } ?? files.first { $0.lastPathComponent == Self.videoName }
            let used = try? info?.resourceValues(forKeys: keys).contentModificationDate
            return .init(albumID: id, bytes: bytes, lastUsed: used ?? .distantPast)
        }
        let removed = MovingCoverRules.toRemove(saved, inUse: id)
        removed.forEach { try? manager.removeItem(at: Self.place($0)) }
        return removed
    }
}
