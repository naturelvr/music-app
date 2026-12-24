import Foundation

/// Which songs autoplay plays next (0.50.0). YouTube finds them, in the radios of several songs; the rules sort
/// them by the person's taste and leave some out. About a third are favourites, the rest is new. Pure; tested on
/// Ubuntu. `AutoplayPicker` fetches what the rules need.
enum AutoplayRules {
    /// Chosen from the first radio alone, so that there is a next song at once.
    static let firstSongs = 3
    /// Radios besides the one of the song autoplay starts from.
    static let moreSeeds = 2
    /// Every third song is a favourite.
    static let favouriteEvery = 3
    /// At least this many songs between two of the same artist, while there are others.
    static let artistGap = 3
    /// An artist's songs in one go, about 24 songs.
    static let mostByOneArtist = 3
    /// Songs heard this recently stay out.
    static let restHours = 3.0
    /// Early skips of an artist in a row until the others are taken out of the queue.
    static let skipsToMute = 2

    struct Pick: Equatable, Sendable {
        let song: MixSong
        let isFavourite: Bool
        /// For the debug report.
        let reason: String
    }

    // MARK: Whose radios to ask for

    /// Up to two more songs whose radios are asked for: finished ones of this queue first (`finished`, newest
    /// first), then favourites that fit: by an artist that is in the first radio, or the first song's own.
    static func seeds<G: RandomNumberGenerator>(first: MixSong?, radio: [MixSong], finished: [MixSong], favourites: [MixSong],
                                                taste: Taste, using rng: inout G) -> [MixSong] {
        var taken = Set([first?.key].compactMap { $0 })
        var seeds: [MixSong] = []
        // One of what went well just now, so that there is room for a favourite.
        if let good = finished.first(where: { !taken.contains($0.key) && !taste.isOut($0.key) && !$0.isVideo }) {
            taken.insert(good.key)
            seeds.append(good)
        }
        let near = nearness(first: first, radio: radio)
        let fitting = favourites.filter { near[$0.artistKey] != nil && !taken.contains($0.key) && !$0.isVideo && !$0.id.isEmpty }
        let byID = Dictionary(fitting.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let weights = fitting.map { ($0.id, (near[$0.artistKey] ?? 0) * max(taste.song($0.key).score, 0.1)) }
        seeds += RecommendationSeeds.weightedPick(weights, count: moreSeeds - seeds.count, using: &rng).compactMap { byID[$0] }
        return seeds
    }

    /// How close an artist is to where autoplay started: songs in the radio, the first song's artist most.
    private static func nearness(first: MixSong?, radio: [MixSong]) -> [String: Double] {
        var near: [String: Double] = [:]
        for song in radio where !song.artistKey.isEmpty { near[song.artistKey, default: 0] += 1 }
        near = near.mapValues { min($0, 4) }
        if let first, !first.artistKey.isEmpty { near[first.artistKey] = 5 }
        return near
    }

    // MARK: Which songs

    /// `radios`: the first one belongs to the song autoplay started from. `favourites` can be songs that aren't in any
    /// radio. `excluding`: keys of songs in the queue or taken out of it. `muted`: artists skipped just now. `after`: the
    /// artists of the queue's last songs.
    static func picks<G: RandomNumberGenerator>(first: MixSong?, radios: [[MixSong]], favourites: [MixSong], taste: Taste,
                                                excluding: Set<String>, muted: Set<String> = [], after: [String] = [], count: Int, now: Date = Date(),
                                                using rng: inout G) -> [Pick] {
        struct Offer {
            let song: MixSong
            var value: Double
            var radios: Int
        }
        let isChristmas = first.map(MixRules.isChristmas) ?? false
        let rest = now.addingTimeInterval(-restHours * 3600)
        func fits(_ song: MixSong) -> Bool {
            if excluding.contains(song.key) || song.key == first?.key { return false }
            if muted.contains(song.artistKey) || taste.isOut(song.key) || taste.isArtistOut(song.artistKey) { return false }
            if !isChristmas, MixRules.isChristmas(song) { return false }
            return taste.song(song.key).last.map { $0 < rest } ?? true
        }

        var offers: [String: Offer] = [:]
        var order: [String] = []
        for (number, radio) in radios.enumerated() {
            for (place, song) in radio.enumerated() where fits(song) {
                // The first song's radio counts most, and its first songs.
                let value = (number == 0 ? 1 : 0.8) * (1 - Double(place) / Double(radio.count + 10))
                if var offer = offers[song.key] {
                    offer.value += value
                    offer.radios += 1
                    // The song itself rather than its video.
                    if offer.song.isVideo, !song.isVideo { offer = Offer(song: song, value: offer.value, radios: offer.radios) }
                    offers[song.key] = offer
                } else {
                    offers[song.key] = Offer(song: song, value: value, radios: 1)
                    order.append(song.key)
                }
            }
        }
        let near = nearness(first: first, radio: radios.first ?? [])
        for song in favourites where offers[song.key] == nil && fits(song) {
            guard let closeness = near[song.artistKey] else { continue }
            offers[song.key] = Offer(song: song, value: closeness * 0.12, radios: 0)
            order.append(song.key)
        }

        let ranked = order.compactMap { offers[$0] }.map { offer in
            let song = offer.song
            var value = offer.value + 0.7 * taste.liking(artist: song.artistKey) + 0.5 * taste.liking(song: song.key)
            if song.isVideo || MixRules.isOtherVersion(song) { value -= 0.5 }
            // The same song shouldn't bring the same list each time.
            value += Double.random(in: 0..<0.2, using: &rng)
            return (offer: offer, value: value)
        }.sorted { $0.value > $1.value }

        var known = ranked.filter { taste.isFavourite($0.offer.song.key) }.map(\.offer)
        var fresh = ranked.filter { !taste.isFavourite($0.offer.song.key) }.map(\.offer)
        var picks: [Pick] = []
        var lately = after.isEmpty ? first.map { [$0.artistKey] } ?? [] : after
        var times: [String: Int] = [:]

        /// The best whose artist wasn't just there; nil: every artist left was.
        func take(_ pool: inout [Offer], strictly: Bool) -> Offer? {
            let place = pool.firstIndex { offer in
                let artist = offer.song.artistKey
                if artist.isEmpty { return true }
                if times[artist, default: 0] >= mostByOneArtist, strictly { return false }
                return !lately.suffix(strictly ? artistGap : 1).contains(artist)
            }
            return place.map { pool.remove(at: $0) }
        }
        while picks.count < count {
            let wantsFavourite = picks.count % favouriteEvery == favouriteEvery - 1
            var offer = wantsFavourite ? take(&known, strictly: true) ?? take(&fresh, strictly: true)
                : take(&fresh, strictly: true) ?? take(&known, strictly: true)
            if offer == nil { offer = take(&fresh, strictly: false) ?? take(&known, strictly: false) }
            // Only one artist is left.
            if offer == nil { offer = !fresh.isEmpty ? fresh.removeFirst() : !known.isEmpty ? known.removeFirst() : nil }
            guard let offer else { break }
            let song = offer.song
            lately.append(song.artistKey)
            times[song.artistKey, default: 0] += 1
            picks.append(Pick(song: song, isFavourite: taste.isFavourite(song.key), reason: reason(offer.radios, song, taste)))
        }
        return picks
    }

    private static func reason(_ radios: Int, _ song: MixSong, _ taste: Taste) -> String {
        let of = taste.song(song.key)
        let kind = taste.isFavourite(song.key) ? "favourite" : of.plays > 0 ? "known" : "new"
        return "\(kind), in \(radios) radio\(radios == 1 ? "" : "s"), song \(String(format: "%+.1f", of.score)), "
            + "artist \(String(format: "%+.1f", taste.artists[song.artistKey, default: 0]))"
    }
}

/// Early skips of autoplay's songs in this queue, by artist.
struct ArtistSkips: Equatable, Sendable {
    private var inRow: [String: Int] = [:]
    private(set) var muted: Set<String> = []

    /// True: that was the second in a row, the artist's other songs leave the queue.
    mutating func skipped(_ artist: String) -> Bool {
        guard !artist.isEmpty else { return false }
        inRow[artist, default: 0] += 1
        return inRow[artist, default: 0] >= AutoplayRules.skipsToMute && muted.insert(artist).inserted
    }

    /// One of the artist's songs was heard for a while.
    mutating func heard(_ artist: String) { inRow[artist] = nil }
}
