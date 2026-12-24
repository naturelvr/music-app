import Foundation

/// One import, from "looking for the songs" until everything is added. It is saved while it runs, so it goes on
/// where it stopped when Vela was closed.
struct ImportJob: Codable, Equatable, Identifiable, Sendable {
    enum Stage: String, Codable, Sendable {
        case finding
        /// Everything is looked up; nothing is added yet.
        case ready
        case added
    }

    /// A playlist, or the liked songs.
    struct List: Codable, Equatable, Sendable {
        var name: String
        var isLiked = false
        /// Places in `songs`, in the playlist's order.
        var songs: [Int]
        var addedAt: [Date?] = []
        /// The playlist in Vela, once it is added.
        var playlistID: UUID?
    }

    struct Answer: Codable, Equatable, Sendable {
        /// Best first. One that is sure stands alone. Empty: nothing found.
        var choices: [ImportChoice] = []
        /// What the person picked, by video id.
        var picked: String?
        /// "None of these".
        var isDismissed = false

        /// The song to add.
        var song: ImportCandidate? {
            if isDismissed { return nil }
            if let picked { return choices.first { $0.candidate.videoID == picked }?.candidate }
            return choices.first.flatMap { $0.doubt == nil ? $0.candidate : nil }
        }

        var isToCheck: Bool { !isDismissed && picked == nil && choices.first?.doubt != nil }
    }

    let id: UUID
    let service: ImportService
    let isFromFile: Bool
    var stage = Stage.finding
    var lists: [List]
    /// Each song once, also when it is in several playlists.
    private(set) var songs: [ImportSong] = []
    /// Same order as `songs`; nil: not looked up yet.
    private(set) var answers: [Answer?] = []
    /// The link shows only the first songs of a longer playlist.
    var isCut = false
    /// How many the service says there are.
    var total: Int?
    /// Songs the service itself no longer has, and lines of a file that couldn't be read.
    var goneSongs = 0
    /// Plays that go into the history together with the songs.
    var plays = 0

    init(id: UUID = UUID(), service: ImportService, isFromFile: Bool, playlists: [ServicePlaylist], liked: ServicePlaylist? = nil) {
        self.id = id
        self.service = service
        self.isFromFile = isFromFile
        lists = []
        var places: [String: Int] = [:]
        for playlist in playlists + [liked].compactMap({ $0 }) {
            var list = List(name: playlist.name, songs: [])
            for (index, song) in playlist.songs.enumerated() {
                let place = places[song.key] ?? songs.count
                if place == songs.count {
                    songs.append(song)
                    answers.append(nil)
                    places[song.key] = place
                }
                // A playlist in Vela has each song once.
                guard !list.songs.contains(place) else { continue }
                list.songs.append(place)
                list.addedAt.append(playlist.addedAt.indices.contains(index) ? playlist.addedAt[index] : nil)
            }
            lists.append(list)
        }
        if liked != nil { lists[lists.count - 1].isLiked = true }
        if songs.isEmpty { stage = .ready }
    }

    /// The name of the page: one playlist, or the whole file.
    var name: String { isFromFile ? service.name : lists.first?.name ?? service.name }

    /// This playlist's import, still with nothing added.
    func isFromLink(of service: ImportService, _ playlist: ServicePlaylist) -> Bool {
        !isFromFile && stage != .added && self.service == service && lists.first?.name == playlist.name
            && Set(songs.map(\.key)) == Set(playlist.songs.map(\.key))
    }

    // MARK: Looking up

    var done: Int { answers.count(where: { $0 != nil }) }

    /// The next songs to look up, in the order of the playlists.
    func waiting(_ count: Int, except running: Set<Int> = []) -> [Int] {
        Array(answers.indices.lazy.filter { answers[$0] == nil && !running.contains($0) }.prefix(count))
    }

    mutating func answer(_ place: Int, with choices: [ImportChoice]) {
        guard answers.indices.contains(place) else { return }
        answers[place] = Answer(choices: choices)
        if stage == .finding, !answers.contains(where: { $0 == nil }) { stage = .ready }
    }

    /// What a page of the service knew better than its file.
    mutating func correct(_ place: Int, seconds: Double?, isExplicit: Bool?) {
        guard songs.indices.contains(place) else { return }
        songs[place].seconds = seconds ?? songs[place].seconds
        songs[place].isExplicit = isExplicit ?? songs[place].isExplicit
    }

    /// YouTube's files name only the video.
    mutating func name(_ place: Int, title: String, artist: String) {
        guard songs.indices.contains(place) else { return }
        songs[place].title = title
        songs[place].artist = artist
    }

    // MARK: The list

    var found: [Int] { answers.indices.filter { answers[$0]?.song != nil } }
    var toCheck: [Int] { answers.indices.filter { answers[$0]?.isToCheck == true } }
    var missing: [Int] {
        answers.indices.filter { place in answers[place].map { $0.song == nil && !$0.isToCheck } ?? false }
    }

    /// How many different songs would be added.
    var songsToAdd: Int { Set(answers.compactMap { $0?.song?.videoID }).count }

    func foundCount(in list: List) -> Int { list.songs.count(where: { answers[$0]?.song != nil }) }
    func doneCount(in list: List) -> Int { list.songs.count(where: { answers[$0] != nil }) }

    /// The person can choose, or choose again: any time before adding, afterwards only what isn't added yet.
    func canPick(_ place: Int) -> Bool {
        guard let answer = answers[place], answer.choices.first?.doubt != nil else { return false }
        return stage == .ready || stage == .added && answer.song == nil
    }

    /// The first four different covers of a playlist.
    func covers(of list: List) -> [String] {
        var covers: [String] = []
        for place in list.songs {
            guard let cover = answers[place]?.song?.artworkURL, !covers.contains(cover) else { continue }
            covers.append(cover)
            if covers.count == 4 { break }
        }
        return covers
    }

    /// Nothing more to do with it.
    var isFinished: Bool { stage == .added && toCheck.isEmpty }

    /// Which playlists a song is in, for "The Night Owls • Road trip".
    func listNames(of place: Int) -> [String] {
        lists.filter { !$0.isLiked && $0.songs.contains(place) }.map(\.name)
    }

    mutating func pick(_ videoID: String?, at place: Int) {
        guard answers.indices.contains(place), var answer = answers[place] else { return }
        answer.picked = videoID
        answer.isDismissed = videoID == nil
        answers[place] = answer
    }

    // MARK: Adding

    /// A list's songs in its order, each video once.
    func songs(for list: List) -> [(song: ImportCandidate, addedAt: Date?)] {
        var seen: Set<String> = []
        return zip(list.songs, list.addedAt).compactMap { (place, addedAt) -> (song: ImportCandidate, addedAt: Date?)? in
            guard let song = answers[place]?.song, seen.insert(song.videoID).inserted else { return nil }
            return (song, addedAt)
        }
    }

    /// `list` with `fresh` put where they belong: right after the song that comes before them in the imported
    /// playlist, whatever else was changed in the meantime.
    static func merged(_ fresh: [String], order: [String], into list: [String]) -> [String] {
        if list.isEmpty { return order.filter(Set(fresh).contains) }
        var result = list
        var present = Set(list)
        let missing = Set(fresh).subtracting(present)
        for (index, id) in order.enumerated() where missing.contains(id) && !present.contains(id) {
            let before = order[..<index].last { present.contains($0) }
            let place = before.flatMap { result.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            result.insert(id, at: place)
            present.insert(id)
        }
        return result
    }

    // MARK: Time

    /// Minutes left at the speed so far; nil: too early to say.
    static func minutesLeft(done: Int, of all: Int, after seconds: Double) -> Int? {
        guard done >= 8, seconds > 3, all > done else { return nil }
        return Int((Double(all - done) * seconds / Double(done) / 60).rounded(.up))
    }
}
