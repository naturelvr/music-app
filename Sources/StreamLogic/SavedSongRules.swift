import Foundation

/// Which played songs stay on the phone (0.32.0). Nikola's rules: up to 5 GB, and a song not
/// played for 60 days goes.
enum SavedSongRules {
    struct File: Equatable, Sendable {
        let videoID: String
        let bytes: Int
        let lastPlayed: Date
    }

    static let limit = 5_000_000_000
    static let keptFor: TimeInterval = 60 * 24 * 60 * 60
    /// A song is saved once it has been listened to this long.
    static let listenedFor: Double = 30
    /// Saving waits until this much is loaded ahead, or the rest of the song.
    static let loadedAhead: Double = 60
    /// A moving cover (0.46.0) waits until this much of the song is loaded ahead: the song comes first.
    static let coverLoadedAhead: Double = 20

    /// The songs to remove: first those not played for too long, then the longest unplayed until the
    /// rest fits. `inUse` songs are never removed.
    static func toRemove(_ files: [File], now: Date, inUse: Set<String>, limit: Int = limit) -> [String] {
        var total = files.reduce(0) { $0 + $1.bytes }
        var removed: [String] = []
        for file in files.sorted(by: { $0.lastPlayed < $1.lastPlayed }) where !inUse.contains(file.videoID) {
            guard now.timeIntervalSince(file.lastPlayed) > keptFor || total > limit else { break }
            removed.append(file.videoID)
            total -= file.bytes
        }
        return removed
    }

    static func isLoadedEnough(position: Double, loadedUntil: Double, length: Double, ahead: Double = loadedAhead) -> Bool {
        loadedUntil >= min(position + ahead, length - 1)
    }

    /// A video ID that is safe as a file name.
    static func isValid(_ videoID: String) -> Bool {
        !videoID.isEmpty && videoID.utf8.count <= 64 && videoID.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
        }
    }

    /// The file's full size from an answer's Content-Range, e.g. "bytes 0-99/4182935".
    static func fileLength(contentRange: String?) -> Int? {
        guard let part = contentRange?.split(separator: "/").last, let length = Int(part), length > 0 else { return nil }
        return length
    }
}
