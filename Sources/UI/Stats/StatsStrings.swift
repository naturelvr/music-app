import Foundation

/// The statistics' text (0.51.0). English only.
enum StatsStrings {
    static func period(_ period: StatsPeriod) -> String {
        switch period {
        case .fourWeeks: String(localized: "stats.fourWeeks", defaultValue: "4 weeks")
        case .sixMonths: String(localized: "stats.sixMonths", defaultValue: "6 months")
        case .year: String(localized: "stats.year", defaultValue: "Year")
        case .allTime: String(localized: "stats.allTime", defaultValue: "All time")
        case let .own(from, to): range(from, to)
        }
    }
    /// Nothing played yet (0.53.0).
    static let emptyTitle = String(localized: "stats.emptyTitle", defaultValue: "Nothing played yet")
    static let emptyText = String(localized: "stats.emptyText",
                                  defaultValue: "Your minutes, top songs and top artists show up here after your first song.")
    static let emptyButton = String(localized: "stats.emptyButton", defaultValue: "Import your history")
    static let ownDates = String(localized: "stats.ownDates", defaultValue: "Your own dates")
    static let from = String(localized: "stats.from", defaultValue: "From")
    static let to = String(localized: "stats.to", defaultValue: "To")
    static let show = String(localized: "stats.show", defaultValue: "Show")
    static let nothing = String(localized: "stats.nothing", defaultValue: "Nothing was played in this time.")

    // MARK: What isn't counted

    static func countedSince(_ day: Int) -> String {
        String(format: String(localized: "stats.countedSince", defaultValue: "Counted since %@."), date(day))
    }
    static func minutesSince(_ day: Int) -> String {
        String(format: String(localized: "stats.minutesSince", defaultValue: "Minutes are counted since %@."), date(day))
    }
    static func noMinutesBefore(_ day: Int) -> String {
        String(format: String(localized: "stats.noMinutesBefore", defaultValue: "Plays in Vela before %@ have no minutes."), date(day))
    }
    static let withoutMinutes = String(localized: "stats.withoutMinutes", defaultValue: "Plays from YouTube’s history have no minutes.")

    // MARK: Your listening

    static let topSongs = String(localized: "stats.topSongs", defaultValue: "Top songs")
    static let topArtists = String(localized: "stats.topArtists", defaultValue: "Top artists")
    static let topAlbums = String(localized: "stats.topAlbums", defaultValue: "Top albums")
    static let whenYouListen = String(localized: "stats.whenYouListen", defaultValue: "When you listen")
    static let newArtists = String(localized: "stats.newArtists", defaultValue: "New artists")
    /// "9 you hadn't heard before"
    static func newArtistsLine(_ count: Int) -> String {
        String(format: String(localized: "stats.newArtistsLine", defaultValue: "%@ you hadn’t heard before"), SettingsStrings.number(count))
    }
    static let skipped = String(localized: "stats.skipped", defaultValue: "Skipped most")
    static let skippedLine = String(localized: "stats.skippedLine", defaultValue: "Songs you leave early")
    static let lookBack = String(localized: "stats.lookBack", defaultValue: "Look back")
    static func yourYear(_ year: Int) -> String {
        String(format: String(localized: "stats.yourYear", defaultValue: "Your %@"), String(year))
    }
    /// "18,204 minutes, 214 artists"
    static func yearLine(_ time: String, artists: Int) -> String {
        String(format: String(localized: "stats.yearLine", defaultValue: "%@, %@"), time, self.artists(artists))
    }
    static func artists(_ count: Int) -> String {
        count == 1
            ? String(localized: "stats.artist.one", defaultValue: "1 artist")
            : String(format: String(localized: "stats.artist.other", defaultValue: "%@ artists"), SettingsStrings.number(count))
    }

    // MARK: Numbers

    static let plays = String(localized: "stats.plays", defaultValue: "Plays")
    static let minutes = String(localized: "stats.minutes", defaultValue: "Minutes")
    /// "114 min"
    static func short(minutes: Int) -> String {
        String(format: String(localized: "stats.min", defaultValue: "%@ min"), SettingsStrings.number(minutes))
    }
    /// "18,204 minutes"
    static func long(minutes: Int) -> String {
        minutes == 1
            ? String(localized: "stats.minutesLong.one", defaultValue: "1 minute")
            : String(format: String(localized: "stats.minutesLong", defaultValue: "%@ minutes"), SettingsStrings.number(minutes))
    }
    static func skips(_ count: Int) -> String {
        String(format: String(localized: "stats.skips", defaultValue: "%@ skips"), SettingsStrings.number(count))
    }

    // MARK: Charts

    /// "22:00"
    static func hour(_ hour: Int) -> String {
        var date = StatsDates.date(0)
        date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: date) ?? date
        return date.formatted(date: .omitted, time: .shortened)
    }
    static func mostAt(_ hour: Int) -> String {
        String(format: String(localized: "stats.mostAt", defaultValue: "Most at %@"), self.hour(hour))
    }
    /// From Monday on; 5 January 1970 was one.
    static func weekday(_ day: Int) -> String { StatsDates.date(4 + day).formatted(.dateTime.weekday(.abbreviated)) }
    static func mostOn(_ day: Int) -> String {
        String(format: String(localized: "stats.mostOn", defaultValue: "Most on %@"), StatsDates.date(4 + day).formatted(.dateTime.weekday(.wide)))
    }
    static func mostIn(_ monthsFirstDay: Int) -> String {
        String(format: String(localized: "stats.mostIn", defaultValue: "Most in %@"), StatsDates.date(monthsFirstDay).formatted(.dateTime.month(.wide)))
    }
    /// Under a bar.
    static func start(_ day: Int, _ unit: StatsBars.Unit, count: Int) -> String {
        let date = StatsDates.date(day)
        return switch unit {
        case .day, .week: date.formatted(.dateTime.day().month(.abbreviated))
        case .month: count == 12 ? date.formatted(.dateTime.month(.abbreviated)) : date.formatted(.dateTime.month(.abbreviated).year(.twoDigits))
        case .year: date.formatted(.dateTime.year())
        }
    }

    // MARK: One song, artist, album, year

    static let song = String(localized: "stats.song", defaultValue: "Song")
    static let artist = String(localized: "stats.artistPage", defaultValue: "Artist")
    static let album = String(localized: "stats.album", defaultValue: "Album")
    static func thisYear(_ rank: Int) -> String {
        String(format: String(localized: "stats.thisYear", defaultValue: "No. %@ this year"), SettingsStrings.number(rank))
    }
    static let leftEarly = String(localized: "stats.leftEarly", defaultValue: "left early")
    static func percent(_ value: Int) -> String { "\(value)%" }
    static let play = String(localized: "stats.play", defaultValue: "Play")
    static let firstHeard = String(localized: "stats.firstHeard", defaultValue: "First heard")
    static let lastHeard = String(localized: "stats.lastHeard", defaultValue: "Last heard")
    static let openArtist = String(localized: "stats.openArtist", defaultValue: "Open artist")
    static let openAlbum = String(localized: "stats.openAlbum", defaultValue: "Open album")
    static func before(_ day: Int) -> String {
        String(format: String(localized: "stats.before", defaultValue: "Before %@"), date(day))
    }
    static let youListened = String(localized: "stats.youListened", defaultValue: "You listened for")
    static let youPlayed = String(localized: "stats.youPlayed", defaultValue: "You played")
    /// "That's 12 days and 15 hours."
    static func asDays(minutes: Int) -> String? {
        let days = minutes / 1440, hours = minutes / 60 % 24
        guard days > 0 else { return hours < 2 ? nil : String(format: thats, self.hours(hours)) }
        return String(format: thats, hours == 0 ? self.days(days)
            : String(format: String(localized: "stats.daysAndHours", defaultValue: "%@ and %@"), self.days(days), self.hours(hours)))
    }
    private static let thats = String(localized: "stats.thats", defaultValue: "That’s %@.")
    private static func days(_ count: Int) -> String {
        count == 1 ? String(localized: "stats.day.one", defaultValue: "1 day")
            : String(format: String(localized: "stats.day.other", defaultValue: "%@ days"), SettingsStrings.number(count))
    }
    private static func hours(_ count: Int) -> String {
        count == 1 ? String(localized: "stats.hour.one", defaultValue: "1 hour")
            : String(format: String(localized: "stats.hour.other", defaultValue: "%@ hours"), SettingsStrings.number(count))
    }
    static let topArtist = String(localized: "stats.topArtist", defaultValue: "Top artist")
    static let topSong = String(localized: "stats.topSong", defaultValue: "Top song")
    static let longestDayTitle = String(localized: "stats.longestDay", defaultValue: "Longest day")
    /// "4 Aug, 6 h 12 min"
    static func longestDay(_ day: Int, seconds: Int) -> String {
        let hours = seconds / 3600, left = SettingsStrings.number(seconds / 60 % 60)
        let time = hours == 0 ? short(minutes: seconds / 60)
            : String(format: String(localized: "stats.hoursAndMinutes", defaultValue: "%1$@ h %2$@ min"), SettingsStrings.number(hours), left)
        return StatsDates.date(day).formatted(.dateTime.day().month(.abbreviated)) + ", " + time
    }
    static let share = String(localized: "stats.share", defaultValue: "Share as a picture")
    static func myYear(_ year: Int) -> String {
        String(format: String(localized: "stats.myYear", defaultValue: "My %@"), String(year))
    }

    // MARK: Dates

    /// "3 May 2021"
    static func date(_ day: Int) -> String { StatsDates.date(day).formatted(.dateTime.day().month(.abbreviated).year()) }
    static func range(_ from: Int, _ to: Int) -> String {
        from == to ? date(from) : (StatsDates.date(from)..<StatsDates.date(to)).formatted(.interval.day().month(.abbreviated).year())
    }
    /// "Today, 09:12", else the date.
    static func moment(_ seconds: Int) -> String {
        let date = Date(timeIntervalSince1970: Double(seconds)), time = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) { return String(format: String(localized: "stats.today", defaultValue: "Today, %@"), time) }
        if Calendar.current.isDateInYesterday(date) { return String(format: String(localized: "stats.yesterday", defaultValue: "Yesterday, %@"), time) }
        return self.date(StatsDates.day(date))
    }
}
