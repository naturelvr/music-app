import Foundation

/// The lines of the iPhone's play log (`Sources/Playback/PlayLog.swift`).
enum PlayLines {
    private struct Play: Encodable {
        let play: UUID
        let videoID, title, artist: String
        let artistID, albumID, album: String?
        let artworkURL: URL?
        let at: Date
        let source: String
    }

    private struct Heard: Encodable {
        let heard: UUID
        let seconds: Int
        let next: Bool?
    }

    private static func line(_ value: some Encodable) -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return String(decoding: (try? encoder.encode(value)) ?? Data(), as: UTF8.self)
    }

    static func play(_ id: UUID, _ song: Song, byAutoplay: Bool, at time: Date) -> String {
        line(Play(play: id, videoID: song.videoID, title: song.title, artist: song.artist, artistID: song.artistID, albumID: song.albumID,
                  album: song.album, artworkURL: song.artworkURL, at: time, source: byAutoplay ? "autoplay" : "picked"))
    }

    static func heard(_ id: UUID, seconds: Double, endedByNext: Bool) -> String {
        line(Heard(heard: id, seconds: Int(seconds.rounded()), next: endedByNext ? true : nil))
    }
}
