import Foundation

/// Every song the window has shown, so it only has to name one. Also writes the rows of all lists.
final class SongBook: @unchecked Sendable {
    /// Screen pixels per point.
    private let scale: Double
    private let lock = NSLock()
    private var songs: [String: Song] = [:]
    /// Artists, albums and playlists, by `SearchItem.key`: what goes into the library when one is kept.
    private var things: [String: SearchItem] = [:]

    init(scale: Double) { self.scale = scale }

    subscript(id: String) -> Song? { lock.withLock { songs[id] } }

    func keep(_ thing: SearchItem) { lock.withLock { things[thing.key] = thing } }
    func thing(_ kind: String, _ id: String) -> SearchItem? { lock.withLock { things[kind + ":" + id] } }

    func covers(_ address: String?, width: Double, height: Double? = nil) -> [String] {
        func pixels(_ points: Double) -> Int { Int((points * scale).rounded(.up)) }
        return address.map { CoverAddress.candidates($0, width: pixels(width), height: pixels(height ?? width)) } ?? []
    }

    /// `line`: the second line, when it isn't the artist.
    func row(_ song: Song, line: String? = nil) -> [String: Any] {
        lock.withLock { songs[song.videoID] = song }
        return ["kind": "song", "id": song.videoID, "title": song.title, "artist": song.artist, "line": line ?? song.artist,
                "length": song.duration ?? "", "covers": covers(song.artworkURL?.absoluteString, width: 48), "explicit": song.isExplicit,
                "album": song.albumID ?? "", "by": song.artistID ?? ""]
    }
}

extension ReleaseKind {
    var text: String {
        switch self {
        case .album: "Album"
        case .single: "Single"
        case .ep: "EP"
        }
    }
}
