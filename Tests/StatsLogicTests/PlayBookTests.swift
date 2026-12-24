import Foundation
import Testing
@testable import StatsLogic

private let day = 86_400
private let gmt = TimeZone(identifier: "GMT")!

private func at(_ year: Int, _ month: Int, _ date: Int, _ hour: Int = 12, _ minute: Int = 0) -> Int {
    CivilDay.number(year, month, date) * day + hour * 3600 + minute * 60
}

private func copy(_ title: String, _ artist: String = "Ann", id: String = "", album: String? = nil, artistKey: String? = nil, isLiked: Bool = false) -> PlayBook.Copy {
    PlayBook.Copy(key: title.lowercased() + "|" + (artistKey ?? artist).lowercased(), artistKey: (artistKey ?? artist).lowercased(),
                  albumKey: album.map { $0.lowercased() }, isSingle: album?.lowercased() == title.lowercased(),
                  title: title, artist: artist, album: album, videoID: id, isLiked: isLiked)
}

/// Plays of one copy.
private extension PlayBookMaker {
    mutating func add(_ copy: PlayBook.Copy, _ plays: [(at: Int, seconds: Int?)], byNext: Bool = false, isVelas: Bool = true) {
        let number = add(copy)
        for play in plays { self.play(number, start: play.at, seconds: play.seconds, byNext: byNext, isVelas: isVelas) }
    }
}

@Suite struct CivilDayTests {
    @Test func bothWays() {
        #expect(CivilDay.number(1970, 1, 1) == 0)
        #expect(CivilDay.number(2026, 12, 24) == 20_811)
        for number in stride(from: -40_000, through: 60_000, by: 7) {
            let date = CivilDay.date(number)
            #expect(CivilDay.number(date.year, date.month, date.day) == number)
        }
        #expect(CivilDay.date(CivilDay.number(2028, 2, 29)) == .init(year: 2028, month: 2, day: 29))
        #expect(CivilDay.date(CivilDay.number(2028, 2, 29) + 1) == .init(year: 2028, month: 3, day: 1))
    }

    @Test func sameAsCalendar() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = gmt
        for number in stride(from: 10_000, through: 25_000, by: 13) {
            let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: Date(timeIntervalSince1970: Double(number * day)))
            let mine = CivilDay.date(number)
            #expect(parts.year == mine.year && parts.month == mine.month && parts.day == mine.day)
            // Calendar: 1 is Sunday.
            #expect((parts.weekday! + 5) % 7 == CivilDay.weekday(number))
        }
    }

    @Test func months() {
        let december = CivilDay.month(CivilDay.number(2026, 12, 24))
        #expect(CivilDay.firstDay(ofMonth: december) == CivilDay.number(2026, 12, 1))
        #expect(CivilDay.firstDay(ofMonth: december + 1) == CivilDay.number(2027, 1, 1))
        #expect(CivilDay.firstDay(ofMonth: december - 11) == CivilDay.number(2026, 1, 1))
    }

    @Test func summerTime() throws {
        // Skopje: an hour ahead in winter, two in summer; the clock changed on 29 March 2026.
        var clock = LocalClock(try #require(TimeZone(identifier: "Europe/Skopje")))
        let read = [at(2026, 3, 28, 23, 30), at(2026, 3, 29, 0, 30), at(2026, 3, 29, 1, 30), at(2026, 12, 24, 22, 59)].map { clock.read($0) }
        #expect(read.map(\.hour) == [0, 1, 3, 23])
        #expect(read.map(\.day) == [CivilDay.number(2026, 3, 29), CivilDay.number(2026, 3, 29), CivilDay.number(2026, 3, 29), CivilDay.number(2026, 12, 24)])
    }
}

@Suite struct PlayBookTests {
    private let today = CivilDay.number(2026, 12, 24)

    @Test func whatCounts() {
        var maker = PlayBookMaker()
        maker.add(copy("One", id: "1"), [(at(2026, 12, 20), 200), (at(2026, 12, 21), 29), (at(2026, 12, 22), 30), (at(2026, 12, 23), nil)])
        maker.add(copy("Two", id: "2"), [(at(2026, 12, 20), 5), (at(2026, 12, 21), 8)], byNext: true)
        let report = maker.book(gmt).report(nil, today: today)
        #expect(report.plays == 3 && report.seconds == 230 && report.withoutTime == 1)
        #expect(report.songs.count == 1)
        #expect(report.skipped.map(\.plays) == [2])
    }

    @Test func copiesAreOneSong() {
        var maker = PlayBookMaker()
        maker.add(copy("Harbour", "Ann, Bob", artistKey: "Ann"), [(at(2020, 1, 1), 100), (at(2020, 1, 2), 100)], isVelas: false)
        maker.add(copy("Harbour", id: "old", album: "Harbour"), [(at(2026, 12, 1), 100)])
        maker.add(copy("Harbour", id: "new", album: "Sea"), [(at(2026, 12, 2), 100)])
        maker.add(copy("Shore", id: "x", album: "Sea"), [(at(2026, 12, 2), 100)])
        let book = maker.book(gmt)
        #expect(book.songs.count == 2 && book.artists.count == 1)
        #expect(book.artists[0].name == "Ann")
        let song = book.songs[book.song("harbour|ann")!]
        #expect(song.shown.videoID == "new")
        // The album, not the single.
        #expect(song.album.map { book.albums[$0].title } == "Sea")
        let report = book.report(nil, today: today)
        #expect(report.songs.byPlays.map(\.plays) == [4, 1])
        #expect(report.albums.byPlays.map { book.albums[$0.item].title } == ["Sea"])
        #expect(report.albums.byPlays[0].plays == 5)
    }

    /// YouTube Music has a hit on its single; the other service knows the album.
    @Test func anAlbumNeverGetsASinglesID() {
        var maker = PlayBookMaker()
        var single = copy("Harbour", id: "h", album: "Harbour"), title = copy("Sea", id: "s", album: "Sea")
        single.albumID = "single"
        title.albumID = "title track's single"
        maker.add(single, [(at(2026, 12, 20), 100)])
        maker.add(copy("Harbour", album: "Sea"), [(at(2026, 1, 1), 100), (at(2026, 1, 2), 100)], isVelas: false)
        maker.add(title, [(at(2026, 12, 21), 100)])
        let book = maker.book(gmt)
        let song = book.songs[book.song("harbour|ann")!]
        #expect(book.albums.map(\.title) == ["Sea"])
        #expect(book.albums[0].id == nil)
        // What plays keeps its own album: name and id belong together.
        #expect(song.shown.videoID == "h" && song.shown.album == "Harbour" && song.shown.albumID == "single")
        var shore = copy("Shore", id: "x", album: "Sea")
        shore.albumID = "album"
        maker.add(shore, [(at(2026, 12, 22), 100)])
        #expect(maker.book(gmt).albums[0].id == "album")
    }

    @Test func likedCopyIsShownAndASingleIsNoAlbum() {
        var maker = PlayBookMaker()
        maker.add(copy("Harbour", id: "liked", album: "Harbour", isLiked: true), [(at(2026, 12, 1), 100)])
        maker.add(copy("Harbour", id: "new"), [(at(2026, 12, 2), 100)])
        let book = maker.book(gmt)
        #expect(book.songs[0].shown.videoID == "liked")
        #expect(book.albums.isEmpty)
        // A title track of a real album.
        maker.add(copy("Boats", id: "b", album: "Harbour"), [(at(2026, 12, 3), 100)])
        #expect(maker.book(gmt).report(nil, today: today).albums.byPlays.map(\.plays) == [3])
    }

    @Test func playsWithoutADate() {
        var maker = PlayBookMaker()
        let one = maker.add(copy("One", id: "1"))
        maker.play(one, start: at(2026, 12, 21), seconds: 100, byNext: false, isVelas: true)
        maker.played(one, count: 6, last: at(2026, 12, 19))
        let book = maker.book(gmt)
        #expect(book.report(nil, today: today).plays == 7)
        #expect(book.report(nil, today: today).withoutDate == 6)
        #expect(book.report(StatsPeriod.fourWeeks.days(today: today), today: today).plays == 1)
        let page = book.page(.song, 0, today: today)
        #expect(page.plays == 7 && page.isFirstOlder && page.first == at(2026, 12, 21))
        #expect(page.last == at(2026, 12, 21))
        // Another service's history knows it.
        maker.add(copy("One"), [(at(2019, 5, 3), 100)], isVelas: false)
        let known = maker.book(gmt).page(.song, 0, today: today)
        #expect(known.first == at(2019, 5, 3) && !known.isFirstOlder)
    }

    @Test func hundredThousandPlaysAreQuick() {
        var maker = PlayBookMaker()
        let songs = (0..<5000).map { maker.add(copy("Song \($0)", "Artist \($0 % 700)", id: "\($0)", album: "Album \($0 % 1500)")) }
        for i in 0..<100_000 { maker.play(songs[i * 7919 % 5000], start: at(2016, 1, 1) + i * 3400, seconds: 20 + i % 300, byNext: i % 9 == 0) }
        let began = ContinuousClock.now
        let book = maker.book(TimeZone(identifier: "Europe/Skopje")!)
        let made = ContinuousClock.now
        let report = book.report(nil, today: today)
        print("book \(made - began), report \(ContinuousClock.now - made)")
        #expect(report.songs.byPlays.count == StatsReport.mostRows && report.songs.count > 4000)
        #expect(ContinuousClock.now - began < .seconds(20))
    }
}

@Suite struct StatsReportTests {
    private let today = CivilDay.number(2026, 12, 24)

    @Test func periods() {
        let made = [StatsPeriod.fourWeeks, .sixMonths, .year].map { StatsBars.starts($0.days(today: today)!) }
        #expect(made.map(\.unit) == [.day, .week, .month])
        #expect(made.map(\.starts.count) == [28, 26, 12])
        #expect(StatsPeriod.allTime.days(today: today) == nil)
        #expect(StatsPeriod.own(from: 5, to: 2).days(today: today) == 2...5)
        #expect(StatsBars.starts(CivilDay.number(2016, 5, 1)...today).unit == .year)
        #expect(StatsBars.starts(CivilDay.number(2016, 5, 1)...today).starts.count == 11)
        // Whole weeks up to the last day.
        let weeks = StatsBars.starts(today - 99...today).starts
        #expect(weeks.last == today - 6 && weeks[0] <= today - 99)
    }

    @Test func aPeriodCountsOnlyItsDays() {
        var maker = PlayBookMaker()
        maker.add(copy("Old", "Bob"), [(at(2026, 11, 26, 23, 59), 600), (at(2024, 1, 1), 600)], isVelas: false)
        maker.add(copy("New"), [(at(2026, 11, 27, 0, 0), 600), (at(2026, 12, 24, 22), 1200), (at(2026, 12, 23, 22), 600)])
        let book = maker.book(gmt), report = book.report(StatsPeriod.fourWeeks.days(today: today), today: today)
        #expect(report.plays == 3 && report.minutes == 40)
        #expect(report.bars.values.first == 10 && report.bars.values.last == 20)
        #expect(report.bars.top == 27)
        #expect(report.hours[22] == 2 && report.hours[0] == 1)
        // 24 December 2026 is a Thursday.
        #expect(report.weekdays[3] == 1 && report.weekdays[2] == 1 && report.weekdays[4] == 1)
        #expect(report.newArtists?.map { book.artists[$0.item].name } == ["Ann"])
        #expect(book.report(nil, today: today).newArtists == nil)
    }

    @Test func nobodyIsNewWhenNothingIsKnownFromBefore() {
        var maker = PlayBookMaker()
        maker.add(copy("New"), [(at(2026, 12, 20), 600)])
        #expect(maker.book(gmt).report(StatsPeriod.fourWeeks.days(today: today), today: today).newArtists == nil)
    }

    @Test func byPlaysAndByTime() {
        var maker = PlayBookMaker()
        maker.add(copy("Often"), [(at(2026, 12, 20), 40), (at(2026, 12, 21), 40), (at(2026, 12, 22), 40)])
        maker.add(copy("Long"), [(at(2026, 12, 20), 900)])
        let book = maker.book(gmt), songs = book.report(nil, today: today).songs
        #expect(songs.byPlays.map { book.songs[$0.item].shown.title } == ["Often", "Long"])
        #expect(songs.byTime.map { book.songs[$0.item].shown.title } == ["Long", "Often"])
        #expect(book.report(nil, today: today).recent.map { book.songs[$0.item].shown.title } == ["Often", "Long"])
    }

    @Test func aHistoryWithoutLengthsShowsPlays() {
        var maker = PlayBookMaker()
        maker.add(copy("A"), [(at(2026, 12, 20), nil), (at(2026, 12, 20, 13), nil)], isVelas: false)
        let bars = maker.book(gmt).report(StatsPeriod.fourWeeks.days(today: today), today: today).bars
        #expect(!bars.isMinutes && bars.values.max() == 2)
    }

    @Test func aSongsPage() {
        var maker = PlayBookMaker()
        let one = maker.add(copy("One", album: "Sea"))
        for month in 1...12 { maker.play(one, start: at(2026, month, 3), seconds: 180, byNext: false) }
        maker.play(one, start: at(2026, 12, 4), seconds: 4, byNext: true)
        maker.add(copy("Two", album: "Sea"), (1...20).map { (at(2026, 12, $0), 60) })
        let book = maker.book(gmt)
        let page = book.page(.song, 0, today: today)
        #expect(page.plays == 12 && page.minutes == 36 && page.skips == 1 && page.leftEarly == 8)
        #expect(page.rank == 2)
        #expect(page.bars?.values == [Int](repeating: 1, count: 12) && page.bars?.isMinutes == false)
        #expect(page.first == at(2026, 1, 3) && page.last == at(2026, 12, 3))
        let album = book.page(.album, 0, today: today)
        #expect(album.plays == 32 && album.songs.map(\.plays) == [20, 12] && album.rank == 1)
        #expect(book.page(.artist, 0, today: today).songs.count == 2)
    }

    @Test func anOldSongShowsItsOwnYears() {
        var maker = PlayBookMaker()
        maker.add(copy("Old"), [(at(2019, 5, 3), 100), (at(2021, 5, 3), 100)])
        let page = maker.book(gmt).page(.song, 0, today: today)
        #expect(page.rank == nil)
        #expect(page.bars?.unit == .month && page.bars?.values.reduce(0, +) == 2)
        #expect(page.bars?.values.first == 1 && page.bars?.values.last == 1)
    }

    @Test func years() {
        var maker = PlayBookMaker()
        maker.add(copy("A", "Bob"), [(at(2023, 12, 31, 23, 50), 600)], isVelas: false)
        maker.add(copy("B"), [(at(2026, 8, 4), 3600), (at(2026, 8, 4, 15), 3600), (at(2026, 12, 1), 600)])
        let book = maker.book(gmt)
        #expect(book.years == [2026, 2023])
        let year = book.year(2026, today: today)
        #expect(year.report.minutes == 130)
        #expect(year.longestDay?.day == CivilDay.number(2026, 8, 4) && year.longestDay?.seconds == 7200)
        #expect(year.report.bars.unit == .month && year.report.bars.values.count == 12 && year.report.bars.top == 7)
        #expect(year.report.newArtists?.count == 1)
        #expect(book.year(2023, today: today).report.newArtists == nil)
    }

    @Test func nothing() {
        let book = PlayBookMaker().book(gmt)
        #expect(book.isEmpty && book.years.isEmpty)
        let report = book.report(nil, today: today)
        #expect(report.plays == 0 && report.bars.top == nil && report.bars.labelled.isEmpty)
        #expect(book.report(StatsPeriod.year.days(today: today), today: today).bars.values.count == 12)
    }

    @Test func labels() {
        func labels(_ unit: StatsBars.Unit, _ count: Int) -> [Int] {
            StatsBars(unit: unit, starts: Array(0..<count), values: [Int](repeating: 1, count: count), isMinutes: true).labelled
        }
        #expect(labels(.day, 28) == [0, 9, 18, 27])
        #expect(labels(.month, 12) == [0, 3, 6, 9])
        #expect(labels(.year, 5) == [0, 1, 2, 3, 4])
        #expect(labels(.day, 1) == [0] && labels(.day, 3) == [0, 2])
    }
}
