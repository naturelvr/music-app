import Foundation

/// An album's moving cover on the phone.
struct MovingCover: Equatable, Sendable {
    let albumID: Int
    let info: MovingCoverInfo
    fileprivate let folder: URL

    var video: URL { folder.appending(path: "cover.mp4") }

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

/// Moving album covers from Apple Music (0.46.0): found by artist and album name (`MovingCoverSource`), loaded
/// on Wi-Fi only, one folder per album. Without a match, or when anything fails, the still cover stays.
/// In Caches: iOS may remove them when the phone runs low on space.
actor MovingCovers {
    static let shared = MovingCovers()

    struct Answer: Sendable {
        var cover: MovingCover?
        /// For the log; nil when there was nothing to do.
        var note: String?
    }

    static let folder = URL.cachesDirectory.appending(path: "MovingCovers", directoryHint: .isDirectory)
    private static let indexFile = folder.appending(path: "index.json", directoryHint: .notDirectory)
    /// A file's modification date is when the cover was last shown.
    private static let infoName = "info.json"
    private static let maxBytes = 60_000_000
    /// Albums with the same name that are asked for a moving cover.
    private static let maxAlbums = 3
    /// Per album and app start.
    private static let maxFailures = 2

    private struct Entry: Codable {
        /// Nil: this album has no moving cover.
        let albumID: Int?
        let asked: Date
    }

    private struct Failed: LocalizedError {
        let errorDescription: String?
    }

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieAcceptPolicy = .never
        configuration.timeoutIntervalForRequest = 20
        configuration.allowsCellularAccess = false
        configuration.allowsExpensiveNetworkAccess = false
        configuration.allowsConstrainedNetworkAccess = false
        configuration.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0"]
        return URLSession(configuration: configuration)
    }()
    /// By `MovingCoverSource.key`; read from disk on first use.
    private lazy var index: [String: Entry] = (try? Data(contentsOf: Self.indexFile))
        .flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    private var loading: [String: Task<Answer, Never>] = [:]
    private var failures: [String: Int] = [:]

    /// Without any request.
    func saved(_ key: String) -> MovingCover? {
        guard let id = index[key]?.albumID, let cover = Self.cover(id) else { return nil }
        let info = Self.place(id).appending(path: Self.infoName)
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: info.path(percentEncoded: false))
        return cover
    }

    /// The saved cover, or the one from Apple Music. Goes on also when nobody waits for it any longer.
    func load(_ key: String, artist: String, album: String) async -> Answer {
        if let cover = saved(key) { return Answer(cover: cover) }
        guard failures[key, default: 0] < Self.maxFailures, !isKnownStill(key) else { return Answer() }
        let isAllowed = await Connectivity.isOnWiFi()
        if let running = loading[key] { return Answer(cover: await running.value.cover) }
        guard isAllowed else { return Answer() }
        let task = Task(priority: .utility) { await fetch(key, artist: artist, album: album) }
        loading[key] = task
        let answer = await task.value
        if loading[key] == task { loading[key] = nil }
        return answer
    }

    /// The setting was switched off.
    func stopLoading() {
        loading.values.forEach { $0.cancel() }
        loading = [:]
    }

    func clear() {
        stopLoading()
        index = [:]
        failures = [:]
        try? FileManager.default.removeItem(at: Self.folder)
    }

    private func isKnownStill(_ key: String) -> Bool {
        guard let entry = index[key], entry.albumID == nil else { return false }
        return Date().timeIntervalSince(entry.asked) < MovingCoverRules.noneKeptFor
    }

    // MARK: From Apple Music

    private func fetch(_ key: String, artist: String, album: String) async -> Answer {
        let name = "Moving cover \"\(album)\" by \(artist)"
        let start = ContinuousClock.now
        do {
            if let free = await SavedSongs.freeSpace(), free < SavedSongs.freeSpaceKept {
                throw Failed(errorDescription: "the phone is almost full")
            }
            let ids = try await albumIDs(key, artist: artist, album: album)
            for id in ids {
                guard let bytes = try await save(id) else { continue }
                try Task.checkCancellation()
                remember(key, id)
                let removed = tidy(keeping: id)
                let took = (ContinuousClock.now - start).formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1)))
                return Answer(cover: Self.cover(id), note: "\(name): album \(id), \(bytes / 1024) KB in \(took)"
                    + (removed.isEmpty ? "" : ", \(removed.count) old ones removed"))
            }
            try Task.checkCancellation()
            remember(key, nil)
            return Answer(note: "\(name): none (\(ids.count) albums match)")
        } catch {
            guard !Task.isCancelled else { return Answer() }
            failures[key, default: 0] += 1
            return Answer(note: "\(name) failed: \(error.localizedDescription)")
        }
    }

    private func albumIDs(_ key: String, artist: String, album: String) async throws -> [Int] {
        // Removed to make room: which album it was is still known.
        if let known = index[key]?.albumID { return [known] }
        let answer = try await get(MovingCoverSource.searchURL(artist: artist, album: album))
        guard let ids = MovingCoverSource.albumIDs(inSearch: answer, key: key) else {
            throw Failed(errorDescription: "the search answer isn't readable")
        }
        return Array(ids.prefix(Self.maxAlbums))
    }

    /// Loads the album's video and makes its blurred copies. Its size, or nil: the album has none.
    private func save(_ id: Int) async throws -> Int? {
        // Another name for an album that is here already.
        if Self.cover(id) != nil { return 0 }
        let playlist: URL
        switch MovingCoverSource.page(try await text(MovingCoverSource.pageURL(albumID: id))) {
        case let .video(url): playlist = url
        case .still: return nil
        case .unknown: throw Failed(errorDescription: "the page of album \(id) isn't readable")
        }
        guard let variant = MovingCoverSource.variant(in: try await text(playlist), at: playlist),
              let file = MovingCoverSource.file(in: try await text(variant), at: variant) else {
            throw Failed(errorDescription: "the video list of album \(id) isn't readable")
        }
        guard file.bytes <= Self.maxBytes else { return nil }

        let manager = FileManager.default
        let part = URL.temporaryDirectory.appending(path: "MovingCover-\(UUID().uuidString)", directoryHint: .isDirectory)
        try manager.createDirectory(at: part, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: part) }
        let video = part.appending(path: "cover.mp4", directoryHint: .notDirectory)
        let (download, response) = try await session.download(from: file.url)
        defer { try? manager.removeItem(at: download) }
        try Self.check(response)
        try manager.moveItem(at: download, to: video)
        let made = try await MovingCoverMaker.make(from: video)
        try Task.checkCancellation()
        try made.soft.write(to: part.appending(path: MovingCover.softName))
        try made.vivid.write(to: part.appending(path: MovingCover.vividName))
        try JSONEncoder().encode(made.info).write(to: part.appending(path: Self.infoName))
        try manager.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try? manager.removeItem(at: Self.place(id))
        try manager.moveItem(at: part, to: Self.place(id))
        return file.bytes
    }

    private func get(_ url: URL?) async throws -> Data {
        guard let url else { throw Failed(errorDescription: "no address") }
        let (data, response) = try await session.data(from: url)
        try Self.check(response)
        return data
    }

    private func text(_ url: URL?) async throws -> String {
        String(decoding: try await get(url), as: UTF8.self)
    }

    private static func check(_ response: URLResponse) throws {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Failed(errorDescription: "HTTP \(status) from \(response.url?.host() ?? "?")") }
    }

    // MARK: On disk

    private static func place(_ id: Int) -> URL {
        folder.appending(path: String(id), directoryHint: .isDirectory)
    }

    private static func cover(_ id: Int) -> MovingCover? {
        let folder = place(id)
        guard let data = try? Data(contentsOf: folder.appending(path: infoName)),
              let info = try? JSONDecoder().decode(MovingCoverInfo.self, from: data),
              info.version == MovingCoverInfo.currentVersion else { return nil }
        let cover = MovingCover(albumID: id, info: info, folder: folder)
        return FileManager.default.fileExists(atPath: cover.video.path(percentEncoded: false)) ? cover : nil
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
            let info = files.first { $0.lastPathComponent == Self.infoName }
            let used = try? info?.resourceValues(forKeys: keys).contentModificationDate
            return .init(albumID: id, bytes: bytes, lastUsed: used ?? .distantPast)
        }
        let removed = MovingCoverRules.toRemove(saved, inUse: id)
        removed.forEach { try? manager.removeItem(at: Self.place($0)) }
        return removed
    }
}
