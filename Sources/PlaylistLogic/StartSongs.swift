import Foundation

/// Home's "Start with these" (0.53.0): the picked artists' own songs from their mixes, one artist after
/// the other, until there is an On repeat. Pure; tested on Ubuntu.
enum StartSongs {
    static let count = 5

    struct Source {
        /// Whose mix it is.
        var artistKey: String
        var songs: [MixSong]
    }

    /// The songs' ids.
    static func pick(_ mixes: [Source], count: Int = StartSongs.count) -> [String] {
        var own = mixes.map { mix in mix.songs.filter { $0.artistKey == mix.artistKey }[...] }
        var used = Set<String>()
        var ids: [String] = []
        while ids.count < count, own.contains(where: { !$0.isEmpty }) {
            for place in own.indices where ids.count < count {
                while let song = own[place].popFirst() {
                    guard used.insert(song.key).inserted else { continue }
                    ids.append(song.id)
                    break
                }
            }
        }
        return ids
    }
}
