import Foundation
import Observation

/// The statistics of Settings > Your listening (0.51.0): Vela's play log and history, and what was imported from other
/// services. Worked out off the main thread; the last result stays, so the pages open with it.
@MainActor
@Observable
final class Stats {
    /// Reports point into their book, so both change together.
    struct Edition: Sendable {
        let book: PlayBook
        /// `CivilDay` number.
        let today: Int
        let years: [StatsYear]
        fileprivate(set) var reports: [StatsPeriod: StatsReport] = [:]
        fileprivate let mark: Mark
        let number: Int
    }

    fileprivate struct Mark: Equatable, Sendable {
        var log: Int
        var last: Date?
        var likes: Int
        var imported: [Int]
        var day: Int
    }

    /// Nil: not worked out yet.
    private(set) var edition: Edition?
    /// What Your listening shows.
    private(set) var period = StatsPeriod.fourWeeks

    @ObservationIgnored private let history: PlayHistory
    @ObservationIgnored private let likes: LikedSongs
    @ObservationIgnored private let imported: @MainActor () -> ImportedHistoryStore
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var isAskedAgain = false

    init(history: PlayHistory, likes: LikedSongs, imported: @escaping @MainActor () -> ImportedHistoryStore) {
        self.history = history
        self.likes = likes
        self.imported = imported
    }

    /// Signed out (0.54.0).
    func removeAll() {
        edition = nil
        FoundSongs.shared.removeAll()
    }

    func report(_ period: StatsPeriod) -> StatsReport? { edition?.reports[period] }

    /// Nothing was played in Vela.
    var hasNoHistory: Bool { history.entries.isEmpty }

    func show(_ period: StatsPeriod) {
        self.period = period
        Task { await prepare(period) }
    }

    /// Once more if something was played, liked or imported since.
    func refresh() async {
        if let task {
            isAskedAgain = true
            return await task.value
        }
        let task = Task {
            repeat {
                isAskedAgain = false
                await make()
            } while isAskedAgain
            self.task = nil
        }
        self.task = task
        await task.value
    }

    private func make() async {
        let log = await history.log.text()
        let other = await imported().contents()
        let played = history.entries, liked = Set(likes.entries.map(\.videoID))
        let today = StatsDates.today
        let mark = Mark(log: log.utf8.count, last: played.first?.lastPlayed, likes: liked.count,
                        imported: other?.services.map { other?[$0]?.count ?? 0 } ?? [], day: today)
        guard mark != edition?.mark else { return await prepare(period) }
        let periods = Set(edition.map { Array($0.reports.keys) } ?? []).union([period, .allTime])
        let number = (edition?.number ?? 0) + 1
        edition = await Task.detached(priority: .userInitiated) {
            let book = Self.book(log: ListeningTotals.plays(in: log), history: played, liked: liked, imported: other)
            var made = Edition(book: book, today: today, years: book.years.map { book.year($0, today: today) }, mark: mark, number: number)
            for period in periods { made.reports[period] = book.report(period.days(today: today), today: today) }
            return made
        }.value
        await prepare(period)
    }

    /// A period nobody has asked for yet.
    private func prepare(_ period: StatsPeriod) async {
        guard let edition, edition.reports[period] == nil else { return }
        let made = await Task.detached(priority: .userInitiated) {
            edition.book.report(period.days(today: edition.today), today: edition.today)
        }.value
        if self.edition?.number == edition.number { self.edition?.reports[period] = made }
    }

    // MARK: The book

    nonisolated private static func book(log: [ListeningTotals.Play], history: [PlayHistory.Entry], liked: Set<String>,
                                         imported: ImportedHistory?) -> PlayBook {
        var maker = PlayBookMaker()
        let entries = Dictionary(history.map { ($0.videoID, $0) }, uniquingKeysWith: { first, _ in first })
        var logged: [String: (copy: Int, plays: Int)] = [:]
        // Newest first: a song is written as it was the last time.
        for play in log.reversed() {
            var known = logged[play.videoID] ?? (copy: maker.add(copy(play.title, play.artist, play.album ?? entries[play.videoID]?.album) {
                $0.videoID = play.videoID
                $0.artistID = play.artistID
                $0.albumID = play.albumID
                $0.artworkURL = entries[play.videoID]?.artworkURL ?? play.artworkURL
                $0.duration = entries[play.videoID]?.duration
                $0.isLiked = liked.contains(play.videoID)
            }), plays: 0)
            known.plays += 1
            logged[play.videoID] = known
            maker.play(known.copy, start: Int(play.at.timeIntervalSince1970), seconds: play.seconds, byNext: play.byNext, isVelas: true)
        }
        // The history counted plays before there was a log.
        for entry in history where entry.playCount > (logged[entry.videoID]?.plays ?? 0) {
            let number = logged[entry.videoID]?.copy ?? maker.add(copy(entry.title, entry.artist, entry.album) {
                $0.videoID = entry.videoID
                $0.artworkURL = entry.artworkURL
                $0.duration = entry.duration
                $0.isLiked = liked.contains(entry.videoID)
            })
            maker.played(number, count: entry.playCount - (logged[entry.videoID]?.plays ?? 0), last: Int(entry.lastPlayed.timeIntervalSince1970))
        }
        for service in imported?.services ?? [] {
            guard let plays = imported?[service] else { continue }
            let copies = plays.songs.map { song in
                maker.add(copy(song.title, song.artist, song.album) { $0.videoID = song.videoID ?? "" })
            }
            for play in plays.plays {
                maker.play(copies[play.song], start: play.start, seconds: play.seconds, byNext: play.end == .skipped)
            }
        }
        return maker.book(.current)
    }

    nonisolated private static func copy(_ title: String, _ artist: String, _ album: String?, _ rest: (inout PlayBook.Copy) -> Void) -> PlayBook.Copy {
        let album = album.flatMap { $0.isEmpty ? nil : $0 }
        var made = PlayBook.Copy(key: SameSong.key(title: title, artist: artist, album: album), artistKey: SameSong.artistKey(artist),
                                 albumKey: album.map { SameSong.albumKey($0, artist: artist) },
                                 isSingle: album.map { SameSong.isNamedAfter(title, album: $0) } ?? false,
                                 title: title, artist: artist, album: album)
        rest(&made)
        return made
    }
}

/// Day numbers and moments as dates.
enum StatsDates {
    /// Made anew: the time zone can change on a journey.
    private static var calendar: Calendar { Calendar(identifier: .gregorian) }

    static var today: Int { day(Date()) }

    static func day(_ date: Date) -> Int {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return CivilDay.number(parts.year ?? 1970, parts.month ?? 1, parts.day ?? 1)
    }

    /// Noon of that day, so that no clock change moves it.
    static func date(_ day: Int) -> Date {
        let date = CivilDay.date(day)
        return calendar.date(from: DateComponents(year: date.year, month: date.month, day: date.day, hour: 12)) ?? .distantPast
    }
}

/// Finds songs that are only known by name, from an imported history, so that they get a cover and can be played
/// (0.51.0). Kept in the cache.
@MainActor
@Observable
final class FoundSongs {
    static let shared = FoundSongs()

    /// By the book's song key.
    private(set) var songs: [String: Song] = [:]
    /// Looked for in this session, not there.
    private(set) var missing: Set<String> = []

    @ObservationIgnored private let file = URL.cachesDirectory.appending(path: "stats-songs.json")
    @ObservationIgnored private var isRead = false
    @ObservationIgnored private var running = 0
    @ObservationIgnored private var waiting: [CheckedContinuation<Void, Never>] = []
    @ObservationIgnored private var saving: Task<Void, Never>?

    private static let atOnce = 3

    /// The song as Vela would play it; nil: only its name is known so far.
    func song(for copy: PlayBook.Copy) -> Song? {
        let found = songs[copy.key]
        guard !copy.videoID.isEmpty else { return found }
        return Song(videoID: copy.videoID, title: copy.title, artist: copy.artist, album: copy.album, duration: copy.duration ?? found?.duration,
                    artworkURL: copy.artworkURL ?? found?.artworkURL, artistID: copy.artistID, albumID: copy.albumID)
    }

    func cover(of copy: PlayBook.Copy) -> URL? { copy.artworkURL ?? songs[copy.key]?.artworkURL }

    /// Looks for it if a cover or the song itself isn't known.
    @discardableResult
    func find(_ copy: PlayBook.Copy) async -> Song? {
        await read()
        if copy.artworkURL != nil, !copy.videoID.isEmpty { return song(for: copy) }
        if songs[copy.key] != nil || missing.contains(copy.key) { return song(for: copy) }
        if running >= Self.atOnce {
            await withCheckedContinuation { waiting.append($0) }
        }
        running += 1
        defer {
            running -= 1
            if !waiting.isEmpty { waiting.removeFirst().resume() }
        }
        guard !Task.isCancelled, songs[copy.key] == nil else { return song(for: copy) }
        let wanted = Song(videoID: "", title: copy.title, artist: copy.artist, album: copy.album, duration: nil, artworkURL: nil)
        switch await SongLookup.shared.look(for: wanted) {
        case let .found(song):
            songs[copy.key] = song
            save()
        case .nothing: missing.insert(copy.key)
        case .failed: break
        }
        return song(for: copy)
    }

    /// Signed out (0.54.0): the names come from the imported history.
    func removeAll() {
        saving?.cancel()
        isRead = true
        songs = [:]
        missing = []
        try? FileManager.default.removeItem(at: file)
    }

    private func read() async {
        guard !isRead else { return }
        isRead = true
        let file = file
        let kept = await Task.detached { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Song].self, from: $0) } }.value
        songs.merge(kept ?? [:]) { new, _ in new }
    }

    private func save() {
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            let songs = songs, file = file
            await Task.detached(priority: .utility) { _ = try? JSONEncoder().encode(songs).write(to: file, options: .atomic) }.value
        }
    }
}
