import Foundation

/// Asks YouTube Music for what the mixes need (0.45.0) and puts them together with `MixRules`:
/// about 30 small requests for six mixes, three at a time.
struct MixMaker: Sendable {
    struct FollowedArtist: Sendable {
        let id: String
        let name: String
        let photoURL: String?
        let lastPlayed: Date?
    }

    struct Input: Sendable {
        /// The last 30 days, one row per song, newest first.
        var recent: [PlayedSong]
        /// Every song ever played or liked.
        var known: [Song]
        /// Newest followed first.
        var followed: [FollowedArtist]
    }

    struct Made: Sendable {
        var mixes: [Mix] = []
        /// Mixes that are missing because YouTube didn't answer.
        var failed = 0
        var isOffline = false
        /// For the debug report.
        var notes: [String] = []

        mutating func add(_ look: Look) {
            isOffline = isOffline || look.isOffline
            notes += look.problems
        }
    }

    /// What was found for one mix.
    struct Look: Sendable {
        var radios: [[Song]] = []
        /// "Fans might also like", as `SameSong.artistKey`.
        var similar: Set<String> = []
        var isOffline = false
        var problems: [String] = []

        mutating func note(_ error: any Error, _ what: String) {
            isOffline = isOffline || BrowseFailure.isOffline(error)
            problems.append("\(what) failed (\(BrowseFailure.detail(error)))")
        }
    }

    let radio: any SongRadio

    // MARK: From the listening

    private struct Job: Sendable {
        let lead: String
        let seeds: [String]
        var artistID: String?
        var look = Look()
    }

    /// `having`: today's listening mixes that stay.
    func listening(_ input: Input, having: [Mix], now: Date) async -> Made {
        let recent = input.recent.map { MixSong($0.song, plays: $0.plays) }.filter { !MixRules.isChristmas($0) }
        let kept = having.map(\.artistKey)
        let ranking = MixRules.ranking(recent).filter { !kept.contains($0.key) }
        let leads = MixRules.leads(MixRules.ranking(recent), having: kept)
        guard !leads.isEmpty else { return Made() }
        var rng = SystemRandomNumberGenerator()

        // First what is around each of them, to see which other artists fit.
        var asked = Set<String>()
        var jobs: [Job] = []
        for lead in leads {
            let seeds = MixRules.seeds(recent.filter { $0.artistKey == lead }, count: 2, using: &rng)
            asked.formUnion(seeds)
            jobs.append(Job(lead: lead, seeds: seeds, artistID: input.artistID(lead)))
        }
        var looks = await each(jobs) { job in
            (job.lead, await look(job.look, radiosOf: job.seeds, artistID: job.artistID, isLead: true))
        }
        let around = looks.mapValues { look in
            MixRules.Surroundings(similar: look.similar, inRadios: look.radios.joined().reduce(into: [:]) {
                $0[SameSong.artistKey($1.artist), default: 0] += 1
            })
        }
        let partners = MixRules.partners(of: leads, ranking: ranking, around: around)

        // Then a radio for each partner, or a third one for an artist without partners.
        jobs = []
        for lead in leads {
            var seeds: [String] = []
            for partner in partners[lead, default: []] {
                seeds += MixRules.seeds(recent.filter { $0.artistKey == partner }, count: 1, using: &rng)
            }
            if seeds.isEmpty {
                let own = recent.filter { $0.artistKey == lead && !asked.contains($0.id) }
                seeds = MixRules.seeds(own, count: 1, using: &rng)
            }
            jobs.append(Job(lead: lead, seeds: seeds, look: looks[lead] ?? Look()))
        }
        looks = await each(jobs) { job in
            (job.lead, await look(job.look, radiosOf: job.seeds, artistID: nil, isLead: false))
        }

        let older = input.known.map { MixSong($0) }
        let known = Set((recent + older).map(\.key))
        var used = Set(having.flatMap(\.songs).map { MixSong($0).key })
        var made = Made()
        for lead in leads {
            let look = looks[lead] ?? Look()
            made.add(look)
            let group = [lead] + partners[lead, default: []]
            let mine = MixRules.known(recent, older: older, artists: Set(group), using: &rng)
            let new = MixRules.similar(look.radios.map { $0.map { MixSong($0) } }, excluding: known.union(used),
                                       near: look.similar.union(ranking.map(\.key)), count: MixRules.songs - mine.count)
            guard !new.isEmpty, mine.count + new.count >= MixRules.leastSongs else {
                if look.radios.allSatisfy(\.isEmpty) { made.failed += 1 }
                made.notes.append("\(lead): no mix, \(mine.count) known and \(new.count) new")
                continue
            }
            used.formUnion(new.map(\.key))
            let songs = MixRules.order(mine, new)
            let all: [Song] = input.recent.map(\.song) + input.known + Array(look.radios.joined())
            let names = Self.names(all)
            let others = MixRules.others(in: songs, lead: lead, partners: partners[lead, default: []])
            let first = songs.filter { $0.artistKey == lead } + songs.filter { $0.artistKey != lead }
            let list = Self.songs(songs, from: all)
            made.mixes.append(Mix(kind: .listening, artist: names[lead] ?? lead, artistKey: lead, artistID: input.artistID(lead),
                                  others: others.prefix(3).map { names[$0] ?? $0 },
                                  covers: Self.covers(Self.songs(first, from: all)), songs: list, made: now))
            made.notes.append("\(lead) with \(partners[lead, default: []].joined(separator: ", ")): "
                + "\(mine.count) known, \(new.count) new, \(look.radios.count) radios")
        }
        return made
    }

    // MARK: Of a followed artist

    private struct ArtistLook: Sendable {
        var look = Look()
        var name: String
        var photoURL: String?
        /// The artist's top songs, 100 at most.
        var top: [Song] = []
        var picked: [MixSong] = []
        var hasPage = false
    }

    /// `listening`: the listening mixes of the day. `having`: today's artist mixes that stay.
    func artists(_ input: Input, listening: [Mix], having: [Mix], now: Date) async -> Made {
        let chosen = MixRules.followed(
            input.followed.map { .init(id: $0.id, key: SameSong.artistKey($0.name), lastPlayed: $0.lastPlayed) },
            leads: Set(listening.map(\.artistKey)), having: Set(having.compactMap(\.artistID)))
            .compactMap { id in input.followed.first { $0.id == id } }
        let looks = await each(chosen) { artist in (artist.id, await look(at: artist)) }

        var used = Set((listening + having).flatMap(\.songs).map { MixSong($0).key })
        var made = Made()
        for artist in chosen {
            guard let found = looks[artist.id] else { continue }
            made.add(found.look)
            let key = SameSong.artistKey(found.name)
            let similar = MixRules.similar(found.look.radios.map { $0.map { MixSong($0) } },
                                           excluding: used.union(found.top.map { MixSong($0).key }),
                                           near: found.look.similar, skipping: key, count: MixRules.half)
            guard !similar.isEmpty, found.picked.count + similar.count >= MixRules.leastSongs else {
                if !found.hasPage || (!found.picked.isEmpty && found.look.radios.allSatisfy(\.isEmpty)) { made.failed += 1 }
                made.notes.append("\(found.name): no mix, \(found.picked.count) own and \(similar.count) similar")
                continue
            }
            used.formUnion(similar.map(\.key))
            let list = Self.songs(MixRules.order(found.picked, similar), from: found.top + Array(found.look.radios.joined()))
            made.mixes.append(Mix(kind: .artist, artist: found.name, artistKey: SameSong.artistKey(artist.name), artistID: artist.id,
                                  covers: found.photoURL.map { [$0] } ?? Self.covers(list), songs: list, made: now))
            made.notes.append("\(found.name): \(found.picked.count) of \(found.top.count) own, \(similar.count) similar, "
                + "\(found.look.radios.count) radios")
        }
        return made
    }

    private func look(at artist: FollowedArtist) async -> ArtistLook {
        var found = ArtistLook(name: artist.name, photoURL: artist.photoURL)
        do {
            let page = try await YTMusicBrowse.artist(artist.id)
            found.hasPage = true
            found.name = page.name
            found.photoURL = artist.photoURL ?? page.photoURL
            found.look.similar = Set(page.related.map { SameSong.artistKey($0.name) })
            var tracks = page.topSongs
            if let link = page.topSongsLink, let all = try? await YTMusicBrowse.tracks(link), !all.isEmpty { tracks = all }
            found.top = tracks.map { track in
                var track = track
                if track.artist.isEmpty { track.artist = page.name }
                return Song(track)
            }
        } catch {
            found.look.note(error, "page of \(artist.name)")
            return found
        }
        var rng = SystemRandomNumberGenerator()
        found.picked = MixRules.top(found.top.map { MixSong($0) }, using: &rng)
        found.look = await look(found.look, radiosOf: found.picked.prefix(3).map(\.id), artistID: nil, isLead: false)
        return found
    }

    // MARK: Requests

    /// Adds these songs' radios, and for a lead the artist's page ("Fans might also like").
    private func look(_ before: Look, radiosOf seeds: [String], artistID: String?, isLead: Bool) async -> Look {
        var look = before
        for seed in seeds where !look.isOffline {
            do {
                look.radios.append(try await radioSongs(seed))
            } catch {
                look.note(error, "radio of \(seed)")
            }
        }
        guard isLead, !look.isOffline else { return look }
        do {
            var id = artistID
            if id == nil, let seed = seeds.first { id = try await YTMusicBrowse.songLinks(videoID: seed).artistID }
            if let id { look.similar = Set(try await YTMusicBrowse.artist(id).related.map { SameSong.artistKey($0.name) }) }
        } catch {
            look.note(error, "artist page")
        }
        return look
    }

    /// YouTube Music sometimes sends hardly more than the song itself in the first page.
    private func radioSongs(_ seed: String) async throws -> [Song] {
        let first = try await radio.radio(for: seed)
        guard first.songs.count < 10, let token = first.continuation,
              let next = try? await radio.more(for: seed, continuation: token) else { return first.songs }
        return first.songs + next.songs
    }

    /// Side by side (three at most: `MixRules.mostMixes`), by the name each one gives back.
    private func each<Item: Sendable, Value: Sendable>(
        _ items: [Item], _ work: @escaping @Sendable (Item) async -> (String, Value)
    ) async -> [String: Value] {
        await withTaskGroup(of: (String, Value).self) { group in
            for item in items {
                group.addTask { await work(item) }
            }
            var values: [String: Value] = [:]
            for await (name, value) in group { values[name] = value }
            return values
        }
    }

    // MARK: Pieces

    private static func songs(_ picked: [MixSong], from all: [Song]) -> [Song] {
        let byID = Dictionary(all.map { ($0.videoID, $0) }, uniquingKeysWith: { first, _ in first })
        return picked.compactMap { byID[$0.id] }
    }

    private static func covers(_ songs: [Song]) -> [String] {
        MixRules.covers(songs.map { (artistKey: SameSong.artistKey($0.artist), cover: $0.artworkURL?.absoluteString) })
    }

    /// Each artist's name in its shortest form: "Kendrick Lamar", not "Kendrick Lamar & SZA".
    private static func names(_ songs: [Song]) -> [String: String] {
        var names: [String: String] = [:]
        for song in songs where !song.artist.isEmpty {
            let key = SameSong.artistKey(song.artist)
            if let known = names[key], known.count <= song.artist.count { continue }
            names[key] = song.artist
        }
        return names
    }
}

extension MixMaker.Input {
    /// The page of an artist by `SameSong.artistKey`; nil: ask YouTube.
    func artistID(_ key: String) -> String? {
        followed.first { SameSong.artistKey($0.name) == key }?.id
            ?? recent.first { $0.artistID != nil && SameSong.artistKey($0.artist) == key }?.artistID
    }

    /// Whether there is anything to make a mix from.
    var isEnough: Bool {
        guard followed.isEmpty else { return true }
        let songs = recent.map { MixSong($0.song, plays: $0.plays) }.filter { !MixRules.isChristmas($0) }
        return !MixRules.leads(MixRules.ranking(songs)).isEmpty
    }
}
