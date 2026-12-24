import Foundation

/// Every play that counts, from Vela's log and from other services' history, with one entry per song, artist and album
/// (0.51.0). Built off the main thread by `PlayBookMaker`; nothing is saved. Pure, Foundation only: tested on Ubuntu.
struct PlayBook: Sendable {
    /// How one service, or one copy of a song, writes it.
    struct Copy: Equatable, Sendable {
        /// Equal for copies of one song, and for songs by one artist (`SameSong`).
        var key: String
        var artistKey: String
        /// Equal for one album; nil: unknown.
        var albumKey: String?
        /// The album has the song's name: a single, unless other songs were heard from it.
        var isSingle = false
        var title: String
        var artist: String
        var album: String?
        /// Empty: only its name is known (other services).
        var videoID = ""
        var artistID: String?
        var albumID: String?
        var artworkURL: URL?
        var duration: String?
        var isLiked = false
    }

    struct Song: Equatable, Sendable {
        /// The copy that is shown. Its own album can be the single; `album` is the one it was heard on most.
        var shown: Copy
        /// Places in `artists` and `albums`.
        var artist: Int?
        var album: Int?
        /// Plays from before Vela kept a log: a number, without dates or minutes.
        var before = 0
        /// When the last of those was.
        var beforeLast: Int?
        var key: String { shown.key }
    }

    struct Artist: Equatable, Sendable {
        var key: String
        var name: String
        var id: String?
    }

    struct Album: Equatable, Sendable {
        var key: String
        var title: String
        var artist: Int?
        var id: String?
    }

    /// A play of at least 30 seconds, or one whose length isn't known.
    struct Play: Equatable, Sendable {
        /// Its place in `songs`.
        var song: Int32
        /// Since 1970.
        var start: Int
        /// -1: unknown (YouTube's history).
        var seconds: Int32
        var day: Int32
        var hour: Int8
    }

    /// Next within 30 seconds.
    struct Skip: Equatable, Sendable {
        var song: Int32
        var day: Int32
    }

    /// Shorter plays don't count.
    static let countsFrom = 30

    fileprivate(set) var songs: [Song] = []
    fileprivate(set) var artists: [Artist] = []
    fileprivate(set) var albums: [Album] = []
    /// Oldest first.
    fileprivate(set) var plays: [Play] = []
    fileprivate(set) var skips: [Skip] = []
    /// Vela's first logged play. Earlier ones in Vela have no date.
    fileprivate(set) var logSince: Int?
    fileprivate var songPlaces: [String: Int] = [:]
    fileprivate var artistPlaces: [String: Int] = [:]
    fileprivate var albumPlaces: [String: Int] = [:]

    var isEmpty: Bool { plays.isEmpty && !songs.contains { $0.before > 0 } }

    func song(_ key: String) -> Int? { songPlaces[key] }
    func artist(_ key: String) -> Int? { artistPlaces[key] }
    func album(_ key: String) -> Int? { albumPlaces[key] }
}

struct PlayBookMaker {
    private struct Raw {
        var copy: Int
        var start: Int
        var seconds: Int?
        var byNext: Bool
    }

    private var copies: [PlayBook.Copy] = []
    private var raw: [Raw] = []
    private var before: [(copy: Int, count: Int, last: Int)] = []
    private var logSince: Int?

    /// Returns the copy's number, for its plays.
    mutating func add(_ copy: PlayBook.Copy) -> Int {
        copies.append(copy)
        return copies.count - 1
    }

    mutating func play(_ copy: Int, start: Int, seconds: Int?, byNext: Bool, isVelas: Bool = false) {
        raw.append(Raw(copy: copy, start: start, seconds: seconds, byNext: byNext))
        if isVelas { logSince = min(logSince ?? start, start) }
    }

    /// Plays from before the log: how many, and when the last one was at the latest.
    mutating func played(_ copy: Int, count: Int, last: Int) {
        if count > 0 { before.append((copy, count, last)) }
    }

    func book(_ zone: TimeZone) -> PlayBook {
        var book = PlayBook()
        book.logSince = logSince

        // Plays and the last one, for each copy.
        var times = [Int](repeating: 0, count: copies.count), last = [Int](repeating: .min, count: copies.count)
        for play in raw where counts(play) {
            times[play.copy] += 1
            last[play.copy] = max(last[play.copy], play.start)
        }
        for old in before {
            times[old.copy] += old.count
            last[old.copy] = max(last[old.copy], old.last)
        }

        // One song for all copies with the same key.
        var place = [Int](repeating: 0, count: copies.count)
        var of: [[Int]] = []
        for (i, copy) in copies.enumerated() {
            if let known = book.songPlaces[copy.key] {
                place[i] = known
                of[known].append(i)
            } else {
                book.songPlaces[copy.key] = of.count
                place[i] = of.count
                of.append([i])
            }
        }
        func isBetter(_ a: Int, _ b: Int) -> Bool {
            let (x, y) = (copies[a], copies[b])
            if x.isLiked != y.isLiked { return x.isLiked }
            if x.videoID.isEmpty != y.videoID.isEmpty { return y.videoID.isEmpty }
            return last[a] > last[b]
        }
        var songsOn: [String: Set<Int>] = [:]
        for (i, copy) in copies.enumerated() {
            if let album = copy.albumKey { songsOn[album, default: []].insert(place[i]) }
        }
        for all in of {
            var shown = copies[all.reduce(all[0]) { isBetter($1, $0) ? $1 : $0 }]
            for i in all {
                shown.artistID = shown.artistID ?? copies[i].artistID
                shown.artworkURL = shown.artworkURL ?? copies[i].artworkURL
                shown.duration = shown.duration ?? copies[i].duration
            }
            // The album it was heard on most.
            var onAlbum: [String: Int] = [:]
            for i in all {
                if let album = copies[i].albumKey, !copies[i].isSingle || songsOn[album, default: []].count > 1 { onAlbum[album, default: 0] += times[i] }
            }
            let album = onAlbum.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
            var song = PlayBook.Song(shown: shown)
            if !shown.artistKey.isEmpty {
                let artist = book.artistPlaces[shown.artistKey] ?? book.artists.count
                if artist == book.artists.count {
                    book.artists.append(.init(key: shown.artistKey, name: shown.artist, id: nil))
                    book.artistPlaces[shown.artistKey] = artist
                }
                song.artist = artist
                // "A" rather than "A, B & C".
                for i in all where !copies[i].artist.isEmpty {
                    let name = copies[i].artist
                    if name.count < book.artists[artist].name.count { book.artists[artist] = .init(key: shown.artistKey, name: name, id: nil) }
                    if name == book.artists[artist].name, let id = copies[i].artistID { book.artists[artist].id = id }
                }
            }
            let onIt = all.filter { album != nil && copies[$0].albumKey == album }
            if let album, let first = onIt.first {
                let from = onIt.reduce(first) { isBetter($1, $0) ? $1 : $0 }
                let number = book.albumPlaces[album] ?? book.albums.count
                if number == book.albums.count {
                    book.albums.append(.init(key: album, title: copies[from].album ?? "", artist: song.artist, id: nil))
                    book.albumPlaces[album] = number
                }
                // A title track can have its single's id.
                book.albums[number].id = book.albums[number].id ?? onIt.lazy.filter { !copies[$0].isSingle }.compactMap { copies[$0].albumID }.first
                song.album = number
            }
            book.songs.append(song)
        }

        for old in before {
            let song = place[old.copy]
            book.songs[song].before += old.count
            book.songs[song].beforeLast = max(book.songs[song].beforeLast ?? .min, old.last)
        }
        var clock = LocalClock(zone)
        for play in raw.sorted(by: { $0.start < $1.start }) {
            let song = Int32(place[play.copy])
            let (day, hour) = clock.read(play.start)
            if counts(play) {
                book.plays.append(.init(song: song, start: play.start, seconds: Int32(clamping: play.seconds ?? -1), day: Int32(clamping: day), hour: Int8(hour)))
            } else if play.byNext {
                book.skips.append(.init(song: song, day: Int32(clamping: day)))
            }
        }
        return book
    }

    private func counts(_ play: Raw) -> Bool { play.seconds.map { $0 >= PlayBook.countsFrom } ?? true }
}
