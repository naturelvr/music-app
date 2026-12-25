import Foundation

/// Every play, kept from 0.23.0 on (Nikola, 21 Dec). Read by `Listening` for Your listening (0.44.0).
/// Unlike `PlayHistory` (one row per song, newest 500) nothing is merged or dropped, and the
/// artist's id is kept.
///
/// `play-log.jsonl` in Application Support, one JSON object per line, appended in order off the
/// main thread:
/// - a play: `{"play": id, "videoID", "title", "artist", "artistID", "albumID", "album", "artworkURL", "at"}` (album and
///   cover since 0.44.0) when the song
///   is recorded in the history (first sound; Search taps at the tap);
/// - its listening time: `{"heard": id, "seconds"}`, the seconds actually playing so far, written
///   when it pauses, when the next play starts and when the app goes to the background. A play
///   can have several; the last one counts (a crash loses only the time since the last one).
/// Since 0.47.0 also `"source"` (autoplay or picked) and `"next": true` (ended with Next), for an autoplay
/// that learns.
final class PlayLog: Sendable {
    struct Play: Codable, Sendable {
        let play: UUID
        let videoID: String
        let title: String
        let artist: String
        let artistID: String?
        let albumID: String?
        let album: String?
        let artworkURL: URL?
        let at: Date
        /// `autoplay`: autoplay chose the song and nobody tapped it; `picked`: everything else (0.47.0).
        let source: String?
    }

    struct Heard: Codable, Sendable {
        let heard: UUID
        let seconds: Int
        /// True: Next ended it (0.47.0). In at least one of a play's lines, not always the last.
        let next: Bool?
    }

    let fileURL: URL
    private let queue = DispatchQueue(label: "play-log", qos: .utility)

    init() {
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fileURL = folder.appending(path: "play-log.jsonl")
    }

    /// Logs a play; returns its id for `heard(_:seconds:)`.
    func start(_ song: Song, byAutoplay: Bool, at date: Date = Date()) -> UUID {
        let id = UUID()
        write(Play(play: id, videoID: song.videoID, title: song.title, artist: song.artist,
                   artistID: song.artistID, albumID: song.albumID, album: song.album,
                   artworkURL: song.artworkURL, at: date, source: byAutoplay ? "autoplay" : "picked"))
        return id
    }

    func heard(_ id: UUID, seconds: Double, endedByNext: Bool = false) {
        write(Heard(heard: id, seconds: Int(seconds.rounded()), next: endedByNext ? true : nil))
    }

    private func write(_ value: some Encodable & Sendable) {
        let url = fileURL
        queue.async {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard var line = try? encoder.encode(value) else { return }
            line.append(0x0A)
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: line)
            } else {
                try? line.write(to: url, options: .atomic)
            }
        }
    }

    /// Backup (0.27.0): the whole file, after the writes made so far.
    func text() async -> String {
        let url = fileURL
        return await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: (try? String(contentsOf: url, encoding: .utf8)) ?? "") }
        }
    }

    /// Backup import: appends the lines this phone doesn't have.
    func addMissing(_ backup: String) async {
        let url = fileURL
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                defer { continuation.resume() }
                var text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                // The file is there but can't be read: leave it alone.
                if text.isEmpty, let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 { return }
                let lines = BackupMerge.missingLines(in: text, from: backup)
                guard !lines.isEmpty else { return }
                if !text.isEmpty && !text.hasSuffix("\n") { text += "\n" }
                text += lines.joined(separator: "\n") + "\n"
                try? Data(text.utf8).write(to: url, options: .atomic)
            }
        }
    }

    /// Signed out (0.54.0).
    func removeAll() async {
        let url = fileURL
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                try? FileManager.default.removeItem(at: url)
                continuation.resume()
            }
        }
    }

    /// Debug screen: how many plays are logged (read off the main thread).
    func count() async -> Int {
        let url = fileURL
        return await withCheckedContinuation { continuation in
            queue.async {
                let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                let plays = text.split(separator: "\n").filter { $0.hasPrefix("{\"play\"") }.count
                continuation.resume(returning: plays)
            }
        }
    }
}
