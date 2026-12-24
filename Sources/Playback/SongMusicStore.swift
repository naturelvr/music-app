import Foundation

/// What the DJ knows about the songs on the phone (0.47.0). Each song is read once; the answer stays beside
/// the saved songs and goes with them (`SavedSongs`).
actor SongMusicStore {
    static let shared = SongMusicStore()

    struct Answer: Sendable {
        var music: SongMusic?
        /// For the log; nil when it was known already.
        var note: String?
    }

    private struct Kept: Codable {
        /// Goes up when songs are read another way.
        static let currentVersion = 1
        var version = Self.currentVersion
        var music: SongMusic
    }

    static let folder = URL.cachesDirectory.appending(path: "SongMusic", directoryHint: .isDirectory)
    /// Per song and app start.
    private static let maxFailures = 2

    private var failures: [String: Int] = [:]
    /// One song at a time: it needs a lot of memory for a moment.
    private var last: Task<Answer, Never>?

    static func file(_ videoID: String) -> URL {
        folder.appending(path: videoID + ".json", directoryHint: .notDirectory)
    }

    /// The song has to be saved on the phone. Goes on when nobody waits for it any longer.
    func music(of videoID: String) async -> Answer {
        if let known = Self.kept(videoID) { return Answer(music: known) }
        let before = last
        let task = Task(priority: .utility) {
            _ = await before?.value
            return await read(videoID)
        }
        last = task
        return await task.value
    }

    private func read(_ videoID: String) async -> Answer {
        // Read meanwhile, for another pair.
        if let known = Self.kept(videoID) { return Answer(music: known) }
        guard failures[videoID, default: 0] < Self.maxFailures else { return Answer() }
        guard let song = await SavedSongs.shared.song(videoID) else { return Answer(note: "DJ: \(videoID) isn't on the phone") }
        let start = ContinuousClock.now
        do {
            let music = try await SongMusicReader.read(song.url, length: song.seconds)
            let took = (ContinuousClock.now - start).formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1)))
            if SavedSongs.shared.has(videoID), let data = try? JSONEncoder().encode(Kept(music: music)) {
                try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
                try? data.write(to: Self.file(videoID), options: .atomic)
            }
            return Answer(music: music, note: "DJ: \(videoID) read in \(took): \(music.summary)")
        } catch {
            failures[videoID, default: 0] += 1
            return Answer(note: "DJ: \(videoID) can't be read: \(error.localizedDescription)")
        }
    }

    private static func kept(_ videoID: String) -> SongMusic? {
        guard let data = try? Data(contentsOf: file(videoID)), let kept = try? JSONDecoder().decode(Kept.self, from: data),
              kept.version == Kept.currentVersion else { return nil }
        return kept.music
    }
}
