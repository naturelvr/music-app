import Foundation

/// A mix on Home (0.45.0): a fixed list for one day.
struct Mix: Codable, Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable {
        /// From the last 30 days, named after an artist played a lot.
        case listening
        /// A followed artist's own songs and similar ones.
        case artist
    }

    /// New with every mix made.
    var id = UUID()
    let kind: Kind
    let artist: String
    /// `SameSong.artistKey`.
    let artistKey: String
    var artistID: String?
    /// The names after "with" (listening mixes), three at most: more than two shows "and more".
    var others: [String] = []
    /// Four song covers or one picture.
    var covers: [String]
    var songs: [Song]
    let made: Date
}

extension MixSong {
    init(_ song: Song, plays: Int = 0) {
        self.init(id: song.videoID, title: song.title, album: song.album,
                  key: SameSong.key(title: song.title, artist: song.artist, album: song.album),
                  artistKey: SameSong.artistKey(song.artist), isVideo: song.isVideo, plays: plays)
    }
}
