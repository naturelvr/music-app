import Foundation

/// One song from search. The rest of the app only sees this, never the
/// search backend, so the backend can be replaced.
struct Song: Sendable, Hashable, Identifiable, Codable {
    let videoID: String
    let title: String
    let artist: String
    let album: String?
    /// As shown by the service, e.g. "3:34".
    let duration: String?
    /// Any size; the artwork loader requests the size it displays.
    let artworkURL: URL?
    /// YouTube Music's "E" badge (MUSIC_EXPLICIT_BADGE in the search row's `badges`).
    var isExplicit: Bool = false
    /// A music video (official or user upload) rather than an audio track. Set from the radio;
    /// search results are songs only.
    var isVideo: Bool = false
    /// 0.18.0: the song's artist and album pages, when the source gave them (artist and album
    /// pages do; search and older saved songs don't: "Go to artist / album" then asks YouTube).
    var artistID: String? = nil
    var albumID: String? = nil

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
    /// HTTP status, final host and response shape, for the debug screen.
    let detail: String
}

protocol SongSearch: Sendable {
    func search(_ query: String) async throws -> SearchResult
}

/// 0.19.0: the Search tab's mixed results (songs, artists, albums, playlists).
struct CatalogResult: Sendable {
    let items: [SearchItem]
    let timing: SearchTiming
    let detail: String
}

protocol CatalogSearch: Sendable {
    func searchAll(_ query: String) async throws -> CatalogResult
}

enum SearchError: LocalizedError {
    /// The phone has no network.
    case offline
    /// YouTube Music refused the search, or the answer wasn't a search result
    /// (seen behind VPNs and some networks). `detail` is for the debug screen.
    case refused(detail: String)
    /// Another HTTP error, e.g. an outdated client version.
    case http(status: Int, detail: String)

    var errorDescription: String? {
        switch self {
        case .offline:
            "No internet connection. Check Wi-Fi or mobile data."
        case .refused:
            "YouTube Music refused the search or sent an unexpected answer. If you're using a VPN, turn it off, or switch between Wi-Fi and mobile data."
        case let .http(status, _):
            "Search failed with HTTP \(status). If this persists, the client version may need an update."
        }
    }

    var detail: String {
        switch self {
        case .offline: "offline"
        case let .refused(detail), let .http(_, detail): detail
        }
    }
}
