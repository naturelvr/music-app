import Foundation

/// The listening history from another service (0.49.0). Kept beside Vela's own log: only the song, when, how
/// long, and how it ended. It can be removed again as a whole.
struct ImportedPlays: Codable, Equatable, Sendable {
    struct Song: Codable, Hashable, Sendable {
        var title: String
        var artist: String
        var album: String?
        /// Only YouTube's file names the exact song.
        var videoID: String?
    }

    enum End: Int, Codable, Sendable {
        case unknown, finished, skipped, stopped
    }

    struct Play: Equatable, Sendable {
        /// Its place in `songs`.
        var song: Int
        /// When it began, in seconds since 1970.
        var start: Int
        /// Nil: the file doesn't say (YouTube).
        var seconds: Int?
        var end: End
    }

    /// A play counts from here on, as in Spotify's own statistics.
    static let countsFrom = 30

    private(set) var songs: [Song] = []
    /// Four numbers for each play (song, start, seconds or -1, end), saved as bytes: 100,000 plays are read in
    /// a moment and stay a small file.
    private var numbers: [Int32] = []
    private var places: [Song: Int] = [:]

    private enum CodingKeys: String, CodingKey { case songs, numbers }

    init() {}

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        songs = try values.decode([Song].self, forKey: .songs)
        let bytes = try values.decode(Data.self, forKey: .numbers)
        numbers = bytes.withUnsafeBytes { raw in
            (0..<raw.count / 4).map { Int32(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 4, as: Int32.self)) }
        }
        guard bytes.count.isMultiple(of: 16),
              stride(from: 0, to: numbers.count, by: 4).allSatisfy({ songs.indices.contains(Int(numbers[$0])) }) else {
            throw DecodingError.dataCorruptedError(forKey: .numbers, in: values, debugDescription: "plays without a song")
        }
        places = Dictionary(songs.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(songs, forKey: .songs)
        try values.encode(numbers.map(\.littleEndian).withUnsafeBytes { Data($0) }, forKey: .numbers)
    }

    static func == (a: Self, b: Self) -> Bool { a.songs == b.songs && a.numbers == b.numbers }

    var count: Int { numbers.count / 4 }
    var isEmpty: Bool { numbers.isEmpty }

    var plays: [Play] {
        stride(from: 0, to: numbers.count, by: 4).map { (i: Int) -> Play in
            let seconds = Int(numbers[i + 2])
            let end = End(rawValue: Int(numbers[i + 3])) ?? .unknown
            return Play(song: Int(numbers[i]), start: Int(numbers[i + 1]), seconds: seconds < 0 ? nil : seconds, end: end)
        }
    }

    /// Plays of at least 30 seconds, and those without a length.
    var counted: Int {
        var count = 0
        for i in stride(from: 2, to: numbers.count, by: 4) {
            let seconds = Int(numbers[i])
            if seconds < 0 || seconds >= Self.countsFrom { count += 1 }
        }
        return count
    }

    /// When the first and the last play began.
    var span: ClosedRange<Date>? {
        var first = Int.max, last = Int.min
        for i in stride(from: 1, to: numbers.count, by: 4) {
            first = min(first, Int(numbers[i]))
            last = max(last, Int(numbers[i]))
        }
        guard first <= last else { return nil }
        return Date(timeIntervalSince1970: Double(first))...Date(timeIntervalSince1970: Double(last))
    }

    mutating func add(_ song: Song, start: Int, seconds: Int?, end: End) {
        let place = places[song] ?? songs.count
        if place == songs.count {
            songs.append(song)
            places[song] = place
        }
        numbers += [place, start, seconds.map { max($0, 0) } ?? -1, end.rawValue].map(Int32.init(clamping:))
    }

    mutating func add(_ other: ImportedPlays) {
        for play in other.plays { add(other.songs[play.song], start: play.start, seconds: play.seconds, end: play.end) }
    }

    /// Each play once, oldest first. The same play can come twice: a file chosen twice, or Spotify's two files,
    /// one of which rounds the end down to the minute.
    func withoutRepeats() -> ImportedPlays {
        let keys = songs.map { ImportText.fold($0.title) + "\n" + ImportText.fold($0.artist) }
        struct Group: Hashable {
            let key: String
            let seconds: Int?
        }
        var groups: [Group: [Play]] = [:]
        for play in plays { groups[Group(key: keys[play.song], seconds: play.seconds), default: []].append(play) }
        func isRounded(_ play: Play) -> Bool { (play.start + (play.seconds ?? 0)).isMultiple(of: 60) }

        var kept: [Play] = []
        for (group, all) in groups {
            // At the same time: the one that says more comes first.
            let sorted = all.sorted { a, b in
                a.start != b.start ? a.start < b.start : (a.end != .unknown && b.end == .unknown)
            }
            let first = kept.count
            for play in sorted {
                guard kept.count > first, let last = kept.last else {
                    kept.append(play)
                    continue
                }
                let gap = play.start - last.start
                if gap == 0 { continue }
                if gap < 60, group.seconds != nil, isRounded(last) || isRounded(play) {
                    // The exact one stays.
                    if isRounded(last) { kept[kept.count - 1] = play }
                    continue
                }
                kept.append(play)
            }
        }
        var result = ImportedPlays()
        for play in kept.sorted(by: { $0.start != $1.start ? $0.start < $1.start : $0.song < $1.song }) {
            result.add(songs[play.song], start: play.start, seconds: play.seconds, end: play.end)
        }
        return result
    }
}

/// What was imported, by service.
struct ImportedHistory: Codable, Equatable, Sendable {
    private(set) var plays: [String: ImportedPlays] = [:]

    subscript(_ service: ImportService) -> ImportedPlays? { plays[service.rawValue] }

    /// The services with plays, in the order of the page.
    var services: [ImportService] { ImportService.allCases.filter { self[$0]?.isEmpty == false } }
    var isEmpty: Bool { services.isEmpty }

    /// Importing twice changes nothing. Returns how many plays were new.
    @discardableResult
    mutating func add(_ new: ImportedPlays, from service: ImportService) -> Int {
        let before = self[service] ?? ImportedPlays()
        var all = before
        all.add(new)
        all = all.withoutRepeats()
        guard all.count > before.count || before.isEmpty else { return 0 }
        plays[service.rawValue] = all
        return all.count - before.count
    }

    /// From another device (0.58.0): exactly these.
    mutating func set(_ new: ImportedPlays, for service: ImportService) {
        plays[service.rawValue] = new
    }

    mutating func remove(_ service: ImportService) {
        plays[service.rawValue] = nil
    }

    /// Backup import.
    mutating func addMissing(_ other: ImportedHistory) {
        for service in other.services {
            if let plays = other[service] { add(plays, from: service) }
        }
    }
}
