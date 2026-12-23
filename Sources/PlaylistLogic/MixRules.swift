import Foundation

/// A song as the rules of the mixes see it. `key` and `artistKey` come from `SameSong`.
struct MixSong: Equatable, Sendable {
    let id: String
    let title: String
    var album: String? = nil
    /// Equal for copies of one song.
    let key: String
    /// The first artist.
    let artistKey: String
    var isVideo = false
    /// In the last 30 days.
    var plays = 0
}

/// Home's mixes (0.45.0, `design/AUDIT-2.md`): which there are and which songs are in them. Pure;
/// tested on Ubuntu. The app fetches what the rules need (`MixMaker`).
enum MixRules {
    /// Of each kind.
    static let mostMixes = 3
    static let songs = 30
    static let half = 15
    /// A mix with fewer songs isn't shown.
    static let leastSongs = 10
    /// Different songs of an artist in the last 30 days, for a mix named after them.
    static let songsToLead = 4
    static let mostPartners = 2
    /// Similar songs by one artist in a mix.
    static let mostByOneArtist = 2
    /// The day begins at 4 in the morning, so a mix doesn't change during a late evening.
    static let dayStart: TimeInterval = 4 * 60 * 60

    static func day(_ date: Date, calendar: Calendar = .current) -> Date {
        calendar.startOfDay(for: date.addingTimeInterval(-dayStart))
    }

    // MARK: Songs that stay out

    /// Never in a mix, and they don't count for one: else December's songs come back until the end of January.
    static func isChristmas(_ song: MixSong) -> Bool {
        let words = #"\b(?:christmas|xmas|x-mas|santa(?! (?:monica|fe|ana|cruz|barbara|maria|rosa)\b)|jingle bells?|rudolph|snowman|let it snow|winter wonderland|silent night|holy night|feliz navidad|mistletoe|sleigh ride|drummer boy)\b"#
        return matches(song.title, words) || matches(song.album ?? "", words)
    }

    /// Not for new songs: videos, live, covers, karaoke, sped up, remixes. "Live Forever" and "Cover Me" stay.
    static func isOtherVersion(_ song: MixSong) -> Bool {
        song.isVideo
            || matches(song.title, #"\b(?:karaoke|nightcore|sped[ -]up|slowed|reverb)\b"#)
            || matches(song.title, #"(?:[(\[][^()\[\]]*|\s[-–]\s.*)\b(?:live|cover|acoustic|demo|unplugged|instrumental|remix|lyrics?)\b"#)
            || matches(song.album ?? "", #"\blive (?:at|in|from|on)\b|[(\[]live\b|\bunplugged\b|\bkaraoke\b"#)
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: Which mixes

    struct Artist: Equatable, Sendable {
        let key: String
        var plays: Int
        /// Different songs.
        var songs: Int
    }

    /// The artists by their plays; ties: the one played last first (`recent` is newest first).
    static func ranking(_ recent: [MixSong]) -> [Artist] {
        var artists: [Artist] = []
        var places: [String: Int] = [:]
        for song in recent where !song.artistKey.isEmpty {
            if let place = places[song.artistKey] {
                artists[place].plays += song.plays
                artists[place].songs += 1
            } else {
                places[song.artistKey] = artists.count
                artists.append(Artist(key: song.artistKey, plays: song.plays, songs: 1))
            }
        }
        return artists.enumerated()
            .sorted { $0.element.plays != $1.element.plays ? $0.element.plays > $1.element.plays : $0.offset < $1.offset }
            .map(\.element)
    }

    /// Who the listening mixes are named after. `having`: today's mixes that stay.
    static func leads(_ ranking: [Artist], having: [String] = []) -> [String] {
        Array(ranking.lazy.filter { $0.songs >= songsToLead && !having.contains($0.key) }.map(\.key)
            .prefix(max(mostMixes - having.count, 0)))
    }

    /// What YouTube says about an artist.
    struct Surroundings: Equatable, Sendable {
        /// "Fans might also like".
        var similar: Set<String> = []
        /// How many songs an artist has in the radios of the lead's songs.
        var inRadios: [String: Int] = [:]
    }

    /// The other artists played join the mix they fit best, two at most; those that fit nowhere stay out.
    static func partners(of leads: [String], ranking: [Artist], around: [String: Surroundings]) -> [String: [String]] {
        var partners: [String: [String]] = [:]
        for artist in ranking.map(\.key) where !leads.contains(artist) {
            func fit(_ lead: String) -> Int {
                guard let near = around[lead] else { return 0 }
                return near.inRadios[artist, default: 0] + (near.similar.contains(artist) ? 2 : 0)
            }
            let open = leads.filter { partners[$0, default: []].count < mostPartners }
            guard let best = open.max(by: { fit($0) < fit($1) }), fit(best) > 0 else { continue }
            partners[best, default: []].append(artist)
        }
        return partners
    }

    struct Followed: Equatable, Sendable {
        let id: String
        let key: String
        /// nil: never.
        let lastPlayed: Date?
    }

    /// The followed artists that get a mix: played last first, then those never played in the order given.
    /// Artists with a listening mix (`leads`) only when there aren't enough others. `having`: ids of
    /// today's mixes that stay.
    static func followed(_ artists: [Followed], leads: Set<String>, having: Set<String> = []) -> [String] {
        let sorted = artists.enumerated().sorted { one, two in
            let first = one.element.lastPlayed ?? .distantPast, second = two.element.lastPlayed ?? .distantPast
            return first != second ? first > second : one.offset < two.offset
        }.map(\.element)
        let order = sorted.filter { !leads.contains($0.key) } + sorted.filter { leads.contains($0.key) }
        return Array(order.lazy.map(\.id).filter { !having.contains($0) }.prefix(max(mostMixes - having.count, 0)))
    }

    // MARK: Which songs

    /// The songs whose radios are asked for: the more plays, the more likely.
    static func seeds<G: RandomNumberGenerator>(_ songs: [MixSong], count: Int, using rng: inout G) -> [String] {
        RecommendationSeeds.weightedPick(songs.map { ($0.id, Double(max($0.plays, 1))) }, count: count, using: &rng)
    }

    /// Songs the user knows, by these artists: from the last 30 days, the more plays the more likely, then older ones.
    static func known<G: RandomNumberGenerator>(_ recent: [MixSong], older: [MixSong], artists: Set<String>,
                                                using rng: inout G) -> [MixSong] {
        var keys = Set<String>()
        func fitting(_ songs: [MixSong]) -> [MixSong] {
            songs.filter { artists.contains($0.artistKey) && !isChristmas($0) && keys.insert($0.key).inserted }
        }
        let lately = pick(fitting(recent), count: half, using: &rng) { _, song in Double(max(song.plays, 1)) }
        return lately + pick(fitting(older), count: half - lately.count, using: &rng) { _, _ in 1 }
    }

    /// From an artist's top songs, the higher up the more likely.
    static func top<G: RandomNumberGenerator>(_ songs: [MixSong], using rng: inout G) -> [MixSong] {
        var keys = Set<String>()
        let fitting = songs.filter { !isOtherVersion($0) && !isChristmas($0) && keys.insert($0.key).inserted }
        return pick(fitting, count: half, using: &rng) { place, _ in Double(fitting.count - place) }
    }

    private static func pick<G: RandomNumberGenerator>(_ songs: [MixSong], count: Int, using rng: inout G,
                                                       weight: (Int, MixSong) -> Double) -> [MixSong] {
        guard count > 0 else { return [] }
        let byID = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let weights = songs.enumerated().map { ($0.element.id, weight($0.offset, $0.element)) }
        return RecommendationSeeds.weightedPick(weights, count: count, using: &rng).compactMap { byID[$0] }
    }

    /// The best of the radios: songs and artists that are in more than one of them, and artists that are
    /// `near` (similar ones and those the user plays) first; at most two songs an artist.
    static func similar(_ radios: [[MixSong]], excluding: Set<String>, near: Set<String>, skipping skipped: String? = nil,
                        count: Int) -> [MixSong] {
        struct Found {
            var song: MixSong
            var place: Int
            var radios = 0
        }
        var found: [String: Found] = [:]
        var order: [String] = []
        var artistRadios: [String: Int] = [:]
        for radio in radios {
            var here = Set<String>()
            for (place, song) in radio.enumerated() where !isOtherVersion(song) && !isChristmas(song) {
                guard here.insert(song.key).inserted else { continue }
                if found[song.key] == nil { order.append(song.key) }
                var known = found[song.key] ?? Found(song: song, place: place)
                known.radios += 1
                known.place = min(known.place, place)
                found[song.key] = known
            }
            for artist in Set(radio.map(\.artistKey)) { artistRadios[artist, default: 0] += 1 }
        }
        func score(_ item: Found) -> Double {
            (near.contains(item.song.artistKey) ? 2 : 0) + 1.5 * Double(item.radios - 1)
                + 0.7 * Double(artistRadios[item.song.artistKey, default: 1] - 1) - Double(item.place) / 50
        }
        let fitting = order.compactMap { found[$0] }
            .filter { !excluding.contains($0.song.key) && $0.song.artistKey != skipped }
        let scores = fitting.map(score)
        let ranked = fitting.indices.sorted { scores[$0] != scores[$1] ? scores[$0] > scores[$1] : $0 < $1 }
        var picked: [MixSong] = []
        var byArtist: [String: Int] = [:]
        for index in ranked where picked.count < count {
            let song = fitting[index].song
            guard byArtist[song.artistKey, default: 0] < mostByOneArtist else { continue }
            byArtist[song.artistKey, default: 0] += 1
            picked.append(song)
        }
        return picked
    }

    /// Both lists in turn over the whole mix, starting with the first one, without two songs of an artist
    /// after each other where that is possible.
    static func order(_ first: [MixSong], _ second: [MixSong]) -> [MixSong] {
        func places(_ songs: [MixSong], after: Double) -> [(place: Double, song: MixSong)] {
            songs.enumerated().map { ((Double($0.offset) + after) / Double(songs.count), $0.element) }
        }
        var left = (places(first, after: 0) + places(second, after: 0.5)).sorted { $0.place < $1.place }.map { $0.song }
        var ordered: [MixSong] = []
        while !left.isEmpty {
            if let next = left.firstIndex(where: { $0.artistKey != ordered.last?.artistKey }) {
                ordered.append(left.remove(at: next))
                continue
            }
            // Only songs of the last one's artist are left: the latest place between two others.
            let song = left.removeFirst()
            let place = ordered.indices.dropFirst().last {
                ordered[$0 - 1].artistKey != song.artistKey && ordered[$0].artistKey != song.artistKey
            }
            ordered.insert(song, at: place ?? ordered.endIndex)
        }
        return ordered
    }

    // MARK: Name and picture

    /// The other artists of a mix, for its second line: the partners, then those with the most songs in it.
    static func others(in songs: [MixSong], lead: String, partners: [String]) -> [String] {
        ranking(songs.map { song in
            var song = song
            song.plays = 1
            return song
        }).map(\.key).reduce(into: partners) { others, artist in
            if artist != lead, !others.contains(artist) { others.append(artist) }
        }
    }

    /// Four covers, of different artists if possible, else one. A video's picture is wide, so those come last.
    static func covers(_ songs: [(artistKey: String, cover: String?)]) -> [String] {
        let all = songs.compactMap { song in song.cover.map { (artist: song.artistKey, cover: $0) } }
        let square = all.filter { !$0.cover.contains("ytimg.com") }
        var artists = Set<String>()
        let onePerArtist = square.filter { artists.insert($0.artist).inserted }
        switch CollageSelection.make(covers: (onePerArtist + square + all).map { $0.cover }) {
        case .placeholder: return []
        case let .single(cover): return [cover]
        case let .grid(covers): return covers
        }
    }
}
