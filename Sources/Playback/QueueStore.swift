import Foundation

/// The play queue on disk: `queue.json` in Application Support (items with source tags, original and
/// play order, current song, played history, position, shuffle, repeat, context, autoplay state) plus
/// `queue-position.json`, a small file with the current position written every ~5 s while playing,
/// so the whole queue (it can hold every liked song) isn't rewritten that often. Both are written off the main thread
/// (0.52.0), in the order asked for.
/// A missing or broken file means an empty queue, never a crash.
struct QueueStore: Sendable {
    struct Entry: Codable {
        let id: UUID
        let videoID: String
        let song: Song?
        let source: QueueSource
        let query: String?
        let position: Int?
    }

    struct Radio: Codable {
        let seed: String
        let started: Bool
        let continuation: String?
        let buffer: [Song]
        /// Since 0.50.0: the song the token belongs to, and what the radios asked so far still have.
        var source: String?
        var pools: [[Song]]?
    }

    struct Saved: Codable {
        var version = 1
        let context: QueueContext
        /// In the original order (without shuffle).
        let entries: [Entry]
        let playOrder: [UUID]
        let currentID: UUID?
        let history: [UUID]
        let position: Double
        let shuffle: Bool
        let repeatMode: RepeatMode
        let radio: Radio?
        /// Since 0.59.0.
        var start: QueueStart?
    }

    struct Position: Codable {
        let currentID: UUID
        let position: Double
    }

    private let queueURL: URL
    private let positionURL: URL
    private let writing = DispatchQueue(label: "queue.write", qos: .utility)

    init() {
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        queueURL = folder.appending(path: "queue.json")
        positionURL = folder.appending(path: "queue-position.json")
    }

    /// The saved queue, or nil with the reason (nil reason = no file yet).
    func load() -> (saved: Saved?, position: Position?, writtenAt: Date?, problem: String?) {
        guard let data = try? Data(contentsOf: queueURL) else { return (nil, nil, nil, nil) }
        do {
            let saved = try JSONDecoder().decode(Saved.self, from: data)
            let position = (try? Data(contentsOf: positionURL)).flatMap { try? JSONDecoder().decode(Position.self, from: $0) }
            let written = (try? positionURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            return (saved, position, written, nil)
        } catch {
            return (nil, nil, nil, "queue.json could not be read (\(error.localizedDescription)); starting empty")
        }
    }

    func save(_ saved: Saved, failed: @escaping @Sendable (String) -> Void) {
        writing.async {
            do {
                try JSONEncoder().encode(saved).write(to: queueURL, options: .atomic)
            } catch {
                failed(error.localizedDescription)
            }
        }
    }

    func savePosition(_ position: Position) {
        writing.async { try? JSONEncoder().encode(position).write(to: positionURL, options: .atomic) }
    }

    /// Signed out (0.54.0).
    func remove() {
        writing.async {
            try? FileManager.default.removeItem(at: queueURL)
            try? FileManager.default.removeItem(at: positionURL)
        }
    }

    /// Waits until everything asked for so far is written: iOS may stop the app soon.
    func finishWriting() {
        writing.sync {}
    }
}
