import Foundation

/// One song from search. The rest of the app only sees this, never the
/// search backend, so the backend can be replaced.
struct Song: Sendable, Hashable, Identifiable {
    let videoID: String
    let title: String
    let artist: String
    let album: String?
    /// As shown by the service, e.g. "3:34".
    let duration: String?
    /// Any size; the artwork loader requests the size it displays.
    let artworkURL: URL?

    var id: String { videoID }

    /// `duration` in seconds ("3:34" -> 214). Whole seconds only.
    var durationSeconds: Double? {
        guard let duration else { return nil }
        let parts = duration.split(separator: ":").compactMap { Double($0) }
        guard !parts.isEmpty, parts.count == duration.split(separator: ":").count else { return nil }
        return parts.reduce(0) { $0 * 60 + $1 }
    }
}

struct SearchTiming: Sendable {
    let networkMs: Double
    let parseMs: Double
    let bytes: Int
}

struct SearchResult: Sendable {
    let songs: [Song]
    let timing: SearchTiming
}

protocol SongSearch: Sendable {
    func search(_ query: String) async throws -> SearchResult
}

enum SearchError: LocalizedError {
    case http(status: Int)
    case unreadableResponse

    var errorDescription: String? {
        switch self {
        case let .http(status):
            "Search failed with HTTP \(status). If this persists, the client version may need an update."
        case .unreadableResponse:
            "Search returned a response the app couldn't read."
        }
    }
}
