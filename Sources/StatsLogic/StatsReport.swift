import Foundation

/// Which days the statistics are about (0.51.0).
enum StatsPeriod: Hashable, Sendable {
    case fourWeeks, sixMonths, year, allTime
    /// Day numbers (`CivilDay`), both included.
    case own(from: Int, to: Int)

    static let shown: [StatsPeriod] = [.fourWeeks, .sixMonths, .year, .allTime]

    /// Nil: every play, also those without a date. The last day is today.
    func days(today: Int) -> ClosedRange<Int>? {
        switch self {
        case .fourWeeks: today - 27...today
        case .sixMonths: today - 26 * 7 + 1...today
        // This month and the eleven before it.
        case .year: CivilDay.firstDay(ofMonth: CivilDay.month(today) - 11)...today
        case .allTime: nil
        case let .own(from, to): min(from, to)...max(from, to)
        }
    }
}

/// The bars of a chart.
struct StatsBars: Equatable, Sendable {
    enum Unit: Equatable, Sendable { case day, week, month, year }

    var unit: Unit
    /// Each bar's first day.
    var starts: [Int]
    var values: [Int]
    /// Else plays.
    var isMinutes: Bool

    /// The highest bar, the later one of two; nil: there is nothing.
    var top: Int? {
        guard let most = values.max(), most > 0 else { return nil }
        return values.lastIndex(of: most)
    }

    static func starts(_ days: ClosedRange<Int>) -> (unit: Unit, starts: [Int]) {
        let count = days.count
        if count <= 62 { return (.day, Array(days)) }
        // Whole weeks that end with the last day.
        if count <= 280 { return (.week, Array(stride(from: days.upperBound - 6 - (count - 1) / 7 * 7, through: days.upperBound, by: 7))) }
        let months = CivilDay.month(days.lowerBound)...CivilDay.month(days.upperBound)
        if months.count <= 48 { return (.month, months.map(CivilDay.firstDay(ofMonth:))) }
        let years = CivilDay.date(days.lowerBound).year...CivilDay.date(days.upperBound).year
        return (.year, years.map { CivilDay.number($0, 1, 1) })
    }

    /// Up to four bars that get a text under them.
    var labelled: [Int] {
        let count = values.count
        if count <= 7, unit == .year { return Array(0..<count) }
        if unit == .month, count == 12 { return [0, 3, 6, 9] }
        guard count > 4 else { return count < 2 ? Array(0..<count) : [0, count - 1] }
        return [0, (count - 1) / 3, (count - 1) * 2 / 3, count - 1]
    }
}

/// A song, artist or album with its numbers.
struct StatsRow: Equatable, Hashable, Sendable {
    /// Its place in the book.
    var item: Int
    var plays: Int
    var seconds: Int
    /// Since 1970.
    var last: Int
    var minutes: Int { seconds / 60 }
}

struct StatsReport: Equatable, Sendable {
    /// Best first, by plays and by time; at most `mostRows` of each.
    struct Ranking: Equatable, Sendable {
        var byPlays: [StatsRow] = []
        var byTime: [StatsRow] = []
        var count = 0
    }

    var plays = 0
    var seconds = 0
    /// Plays whose length isn't known.
    var withoutTime = 0
    /// Plays from before Vela's log, which have no date.
    var withoutDate = 0
    var songs = Ranking()
    var artists = Ranking()
    var albums = Ranking()
    /// Newest first.
    var recent: [StatsRow] = []
    var bars = StatsBars(unit: .day, starts: [], values: [], isMinutes: true)
    /// Plays by hour, and by weekday from Monday on.
    var hours = [Int](repeating: 0, count: 24)
    var weekdays = [Int](repeating: 0, count: 7)
    /// Artists first heard in these days, by plays; nil: nobody can tell, nothing is known from before them.
    var newArtists: [StatsRow]?
    /// Songs left within 30 seconds at least twice; `plays` is how often.
    var skipped: [StatsRow] = []

    var minutes: Int { seconds / 60 }
    static let mostRows = 500
}

/// One song's, artist's or album's own page.
struct StatsPage: Equatable, Sendable {
    var plays = 0
    var seconds = 0
    /// Left within 30 seconds.
    var skips = 0
    /// Its songs; empty for a song.
    var songs: [StatsRow] = []
    /// Its place among the others this calendar year, from 1.
    var rank: Int?
    /// Nil: no play has a date.
    var bars: StatsBars?
    /// Since 1970.
    var first: Int?
    /// It was heard before that too, but nobody wrote down when.
    var isFirstOlder = false
    var last: Int?

    var minutes: Int { seconds / 60 }
    /// Nil: nothing to compare.
    var leftEarly: Int? {
        plays + skips == 0 ? nil : Int((Double(skips) / Double(plays + skips) * 100).rounded())
    }
}

/// A year to look back at.
struct StatsYear: Equatable, Sendable {
    let year: Int
    var report: StatsReport
    /// The day with the most time.
    var longestDay: (day: Int, seconds: Int)?

    static func == (a: Self, b: Self) -> Bool {
        a.year == b.year && a.report == b.report && a.longestDay?.day == b.longestDay?.day && a.longestDay?.seconds == b.longestDay?.seconds
    }
}

extension PlayBook {
    enum Kind: Sendable { case song, artist, album }

    private struct Sum {
        var plays = 0
        var seconds = 0
        var last = Int.min
        mutating func add(plays more: Int = 1, seconds s: Int, last at: Int) {
            plays += more
            seconds += s
            last = max(last, at)
        }
    }

    /// The plays of these days; found quickly, they are in order.
    private func range(_ days: ClosedRange<Int>?) -> Range<Int> {
        guard let days else { return plays.indices }
        func first(_ day: Int) -> Int {
            var low = 0, high = plays.count
            while low < high {
                let middle = (low + high) / 2
                if Int(plays[middle].day) < day { low = middle + 1 } else { high = middle }
            }
            return low
        }
        return first(days.lowerBound)..<first(days.upperBound + 1)
    }

    /// The first day something is known from, also Vela's plays without a date.
    private var firstKnownDay: Int? {
        let old = songs.lazy.compactMap(\.beforeLast).min().map { CivilDay.floorDivide($0, 86_400) }
        return [plays.first.map { Int($0.day) }, old].compactMap { $0 }.min()
    }

    // MARK: A period

    func report(_ days: ClosedRange<Int>?, today: Int) -> StatsReport {
        var report = StatsReport()
        var bySong = [Sum](repeating: Sum(), count: songs.count)
        let range = range(days)
        for play in plays[range] {
            let seconds = max(Int(play.seconds), 0)
            bySong[Int(play.song)].add(seconds: seconds, last: play.start)
            report.seconds += seconds
            if play.seconds < 0 { report.withoutTime += 1 }
            report.hours[Int(play.hour)] += 1
            report.weekdays[CivilDay.weekday(Int(play.day))] += 1
        }
        report.plays = range.count
        if days == nil {
            for (i, song) in songs.enumerated() where song.before > 0 {
                bySong[i].add(plays: song.before, seconds: 0, last: song.beforeLast ?? .min)
                report.withoutDate += song.before
            }
            report.plays += report.withoutDate
        }

        report.songs = Self.ranking(bySong)
        report.artists = Self.ranking(sums(bySong, artists.count) { $0.artist })
        report.albums = Self.ranking(sums(bySong, albums.count) { $0.album })
        report.recent = Array(Self.rows(bySong).sorted { ($0.last, $1.item) > ($1.last, $0.item) }.prefix(StatsReport.mostRows))

        if let shown = days ?? plays.first.map({ min(Int($0.day), today - 27)...max(today, Int(plays[plays.count - 1].day)) }) {
            report.bars = bars(plays[range], shown, inMinutes: report.seconds > 0)
        }
        var left = [Int](repeating: 0, count: songs.count)
        for skip in skips where days?.contains(Int(skip.day)) ?? true { left[Int(skip.song)] += 1 }
        report.skipped = Array(left.enumerated().filter { $0.element >= 2 }
            .map { StatsRow(item: $0.offset, plays: $0.element, seconds: 0, last: bySong[$0.offset].last) }
            .sorted { ($0.plays, $0.last, $1.item) > ($1.plays, $1.last, $0.item) }.prefix(StatsReport.mostRows))

        if let days, let known = firstKnownDay, known < days.lowerBound {
            var old = [Bool](repeating: false, count: artists.count)
            for play in plays[..<range.lowerBound] { if let artist = songs[Int(play.song)].artist { old[artist] = true } }
            for song in songs where song.before > 0 { if let artist = song.artist { old[artist] = true } }
            report.newArtists = Self.rows(sums(bySong, artists.count) { $0.artist }).filter { !old[$0.item] }.sorted(by: Self.isMorePlayed)
        }
        return report
    }

    private func sums(_ bySong: [Sum], _ count: Int, _ of: (Song) -> Int?) -> [Sum] {
        var all = [Sum](repeating: Sum(), count: count)
        for (i, sum) in bySong.enumerated() where sum.plays > 0 {
            if let place = of(songs[i]) { all[place].add(plays: sum.plays, seconds: sum.seconds, last: sum.last) }
        }
        return all
    }

    private static func rows(_ sums: [Sum]) -> [StatsRow] {
        sums.enumerated().compactMap { i, sum in
            sum.plays > 0 ? StatsRow(item: i, plays: sum.plays, seconds: sum.seconds, last: sum.last) : nil
        }
    }

    private static func ranking(_ sums: [Sum]) -> StatsReport.Ranking {
        let rows = rows(sums)
        return .init(byPlays: Array(rows.sorted(by: isMorePlayed).prefix(StatsReport.mostRows)),
                     byTime: Array(rows.sorted { ($0.seconds, $0.plays, $0.last, $1.item) > ($1.seconds, $1.plays, $1.last, $0.item) }
                         .prefix(StatsReport.mostRows)),
                     count: rows.count)
    }

    /// Ties: the one played last.
    private static func isMorePlayed(_ a: StatsRow, _ b: StatsRow) -> Bool {
        (a.plays, a.last, b.item) > (b.plays, b.last, a.item)
    }

    /// `some`: plays of these days, in order.
    private func bars(_ some: some Sequence<Play>, _ days: ClosedRange<Int>, inMinutes: Bool) -> StatsBars {
        let (unit, starts) = StatsBars.starts(days)
        var values = [Int](repeating: 0, count: starts.count)
        var place = 0
        for play in some {
            while place + 1 < starts.count, starts[place + 1] <= Int(play.day) { place += 1 }
            values[place] += inMinutes ? max(Int(play.seconds), 0) : 1
        }
        return StatsBars(unit: unit, starts: starts, values: inMinutes ? values.map { $0 / 60 } : values, isMinutes: inMinutes)
    }

    // MARK: One song, artist or album

    func page(_ kind: Kind, _ item: Int, today: Int) -> StatsPage {
        let mine: [Bool] = songs.enumerated().map { i, song in
            switch kind {
            case .song: i == item
            case .artist: song.artist == item
            case .album: song.album == item
            }
        }
        var page = StatsPage()
        var bySong = [Sum](repeating: Sum(), count: kind == .song ? 0 : songs.count)
        var own: [Play] = []
        for play in plays where mine[Int(play.song)] {
            own.append(play)
            page.seconds += max(Int(play.seconds), 0)
            if kind != .song { bySong[Int(play.song)].add(seconds: max(Int(play.seconds), 0), last: play.start) }
        }
        page.plays = own.count
        page.skips = skips.count { mine[Int($0.song)] }
        page.first = own.first?.start
        page.last = own.last?.start
        for (i, song) in songs.enumerated() where mine[i] && song.before > 0 {
            page.plays += song.before
            if kind != .song { bySong[i].add(plays: song.before, seconds: 0, last: song.beforeLast ?? .min) }
            page.last = [page.last, song.beforeLast].compactMap { $0 }.max()
            // Only another service's history reaches further back than the log.
            if let since = logSince ?? song.beforeLast, page.first.map({ $0 >= since }) ?? true {
                page.first = since
                page.isFirstOlder = true
            }
        }
        page.songs = Self.rows(bySong).sorted(by: Self.isMorePlayed)

        // The last twelve months; an old favourite has all its years.
        if let day = own.last.map({ Int($0.day) }), let days = StatsPeriod.year.days(today: today) {
            let lately = own.drop { Int($0.day) < days.lowerBound }
            page.bars = day >= days.lowerBound ? bars(lately, days.lowerBound...max(today, day), inMinutes: false)
                : bars(own, min(Int(own[0].day), day - 364)...day, inMinutes: false)
        }

        let year = CivilDay.date(today).year
        let report = plays[range(CivilDay.number(year, 1, 1)...CivilDay.number(year, 12, 31))]
        var thisYear = [Sum](repeating: Sum(), count: songs.count)
        for play in report { thisYear[Int(play.song)].add(seconds: 0, last: play.start) }
        let all = switch kind {
        case .song: thisYear
        case .artist: sums(thisYear, artists.count) { $0.artist }
        case .album: sums(thisYear, albums.count) { $0.album }
        }
        page.rank = Self.rows(all).sorted(by: Self.isMorePlayed).firstIndex { $0.item == item }.map { $0 + 1 }
        return page
    }

    // MARK: Years

    /// Newest first; only those with plays that have a date.
    var years: [Int] {
        guard let first = plays.first, let last = plays.last else { return [] }
        return (CivilDay.date(Int(first.day)).year...CivilDay.date(Int(last.day)).year).reversed().filter {
            !range(Self.days(ofYear: $0)).isEmpty
        }
    }

    static func days(ofYear year: Int) -> ClosedRange<Int> { CivilDay.number(year, 1, 1)...CivilDay.number(year, 12, 31) }

    func year(_ year: Int, today: Int) -> StatsYear {
        let days = Self.days(ofYear: year)
        var made = StatsYear(year: year, report: report(days, today: today))
        var ofDay: [Int32: Int] = [:]
        for play in plays[range(days)] where play.seconds > 0 { ofDay[play.day, default: 0] += Int(play.seconds) }
        made.longestDay = ofDay.max { ($0.value, $1.key) < ($1.value, $0.key) }.map { (Int($0.key), $0.value) }
        return made
    }
}
