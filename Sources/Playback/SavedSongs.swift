import Foundation

/// Played songs kept on the phone, one file each, so they start at once and play without a network.
/// A file's modification date is when the song was last played. In Caches: iOS may remove them when
/// the phone runs low on space.
actor SavedSongs {
    static let shared = SavedSongs()

    struct Song: Sendable {
        let url: URL
        let seconds: Double
    }

    static let folder = URL.cachesDirectory.appending(path: "Songs", directoryHint: .isDirectory)
    private static let partsFolder = URL.cachesDirectory.appending(path: "SongParts", directoryHint: .isDirectory)
    private static let partLength = 1 << 20
    /// Enough of a file to hold its index.
    private static let startLength = 1 << 16
    static let freeSpaceKept: Int64 = 1_000_000_000

    private struct Failed: LocalizedError {
        let errorDescription: String?
    }

    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration)
    }()
    private var saving: Set<String> = []
    /// Goes up when everything is cleared, so a running download isn't kept.
    private var clears = 0
    private var partsRemoved = false

    private static func file(_ videoID: String) -> URL {
        folder.appending(path: videoID + ".m4a", directoryHint: .notDirectory)
    }

    nonisolated func has(_ videoID: String) -> Bool {
        AutoplayLab.give(videoID)
        return SavedSongRules.isValid(videoID) && FileManager.default.fileExists(atPath: Self.file(videoID).path(percentEncoded: false))
    }

    /// Every saved song's video id.
    func all() -> Set<String> {
        Set(Self.files().map(\.videoID))
    }

    /// The saved song, or nil. Removes a file that isn't whole.
    func song(_ videoID: String) -> Song? {
        guard has(videoID) else { return nil }
        let url = Self.file(videoID)
        guard let list = Self.pieces(of: url) else {
            remove(videoID)
            return nil
        }
        return Song(url: url, seconds: list.seconds)
    }

    /// The song's index, if the file has one and is exactly as long as the index says.
    private static func pieces(of url: URL) -> PieceList? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let start = try? handle.read(upToCount: startLength), let length = try? handle.seekToEnd() else { return nil }
        return PieceList(start: start, fileLength: Int(length))
    }

    nonisolated func remove(_ videoID: String) {
        guard SavedSongRules.isValid(videoID) else { return }
        try? FileManager.default.removeItem(at: Self.file(videoID))
        try? FileManager.default.removeItem(at: SongMusicStore.file(videoID))
    }

    func played(_ videoID: String) {
        guard has(videoID) else { return }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: Self.file(videoID).path(percentEncoded: false))
    }

    func clear() {
        clears += 1
        try? FileManager.default.removeItem(at: Self.folder)
        try? FileManager.default.removeItem(at: SongMusicStore.folder)
    }

    /// Downloads the song and keeps it once the file is whole. Returns a line for the log, nil if
    /// there was nothing to do.
    func save(_ videoID: String, from link: URL, userAgent: String?) async -> String? {
        guard SavedSongRules.isValid(videoID), !has(videoID), saving.insert(videoID).inserted else { return nil }
        defer { saving.remove(videoID) }
        let clearsBefore = clears
        let start = ContinuousClock.now
        let part = Self.partsFolder.appending(path: UUID().uuidString, directoryHint: .notDirectory)
        defer { try? FileManager.default.removeItem(at: part) }
        do {
            if let free = await Self.freeSpace(), free < Self.freeSpaceKept {
                throw Failed(errorDescription: "the phone is almost full")
            }
            let bytes = try await download(link, to: part, userAgent: userAgent)
            guard Self.pieces(of: part) != nil else { throw Failed(errorDescription: "the file isn't whole or has no index") }
            guard clears == clearsBefore else { return "\(videoID) not saved: the cache was cleared" }
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: part, to: Self.file(videoID))
            let took = ContinuousClock.now - start
            return "\(videoID) saved on the phone: \(bytes / 1024) KB in \(took.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))))"
        } catch {
            return "\(videoID) not saved: \(error.localizedDescription)"
        }
    }

    /// Off the actor: iOS may take a while to work this out, and a tapped song must not wait for it.
    static func freeSpace() async -> Int64? {
        await Task.detached(priority: .utility) {
            try? URL.cachesDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                .volumeAvailableCapacityForImportantUsage
        }.value
    }

    /// In parts, like AVPlayer does. A failed part is tried once more.
    private func download(_ link: URL, to file: URL, userAgent: String?) async throws -> Int {
        try FileManager.default.createDirectory(at: Self.partsFolder, withIntermediateDirectories: true)
        guard FileManager.default.createFile(atPath: file.path(percentEncoded: false), contents: nil) else {
            throw Failed(errorDescription: "couldn't create the file")
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        var offset = 0
        var length = Int.max
        while offset < length {
            var request = URLRequest(url: link)
            request.setValue("bytes=\(offset)-\(min(offset + Self.partLength, length) - 1)", forHTTPHeaderField: "Range")
            if let userAgent { request.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
            let (data, response): (Data, URLResponse)
            do {
                (data, response) = try await session.data(for: request)
            } catch {
                try await Task.sleep(for: .seconds(2))
                (data, response) = try await session.data(for: request)
            }
            let answer = response as? HTTPURLResponse
            guard answer?.statusCode == 206, !data.isEmpty,
                  let total = SavedSongRules.fileLength(contentRange: answer?.value(forHTTPHeaderField: "Content-Range")),
                  length == .max || length == total else {
                throw Failed(errorDescription: "HTTP \(answer?.statusCode ?? 0) at \(offset / 1024) KB")
            }
            length = total
            try handle.write(contentsOf: data)
            offset += data.count
        }
        return offset
    }

    /// Removes what the rules say, and says what is left.
    func tidy(inUse: Set<String>) -> (removed: [String], summary: String) {
        if !partsRemoved {
            partsRemoved = true
            // Left behind if the app was closed while saving.
            if saving.isEmpty { try? FileManager.default.removeItem(at: Self.partsFolder) }
        }
        let files = Self.files()
        let removed = SavedSongRules.toRemove(files, now: Date(), inUse: inUse)
        removed.forEach(remove)
        let left = files.filter { !removed.contains($0.videoID) }
        let bytes = left.reduce(0) { $0 + $1.bytes }
        return (removed, "\(left.count), \(bytes / 1_000_000) MB of \(SavedSongRules.limit / 1_000_000) MB")
    }

    private static func files() -> [SavedSongRules.File] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []
        return urls.compactMap { url in
            guard url.pathExtension == "m4a", let values = try? url.resourceValues(forKeys: keys),
                  let bytes = values.fileSize, let played = values.contentModificationDate else { return nil }
            return .init(videoID: url.deletingPathExtension().lastPathComponent, bytes: bytes, lastPlayed: played)
        }
    }
}
