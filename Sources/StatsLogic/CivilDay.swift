import Foundation

/// Days as numbers (0.51.0): 0 is 1 January 1970, in the phone's own time. With 100,000 plays this is much faster
/// than asking `Calendar` for each one.
enum CivilDay {
    struct Date: Equatable, Hashable, Sendable {
        var year: Int
        var month: Int
        var day: Int
    }

    static func number(_ year: Int, _ month: Int, _ day: Int) -> Int {
        // Years begin in March, so that a leap day is the last day.
        let y = month <= 2 ? year - 1 : year
        let era = floorDivide(y, 400)
        let ofEra = y - era * 400
        let ofYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        return era * 146_097 + ofEra * 365 + ofEra / 4 - ofEra / 100 + ofYear - 719_468
    }

    static func date(_ number: Int) -> Date {
        let z = number + 719_468
        let era = floorDivide(z, 146_097)
        let ofEra = z - era * 146_097
        let year = (ofEra - ofEra / 1460 + ofEra / 36_524 - ofEra / 146_096) / 365
        let ofYear = ofEra - (365 * year + year / 4 - year / 100)
        let m = (5 * ofYear + 2) / 153
        let month = m < 10 ? m + 3 : m - 9
        return Date(year: year + era * 400 + (month <= 2 ? 1 : 0), month: month, day: ofYear - (153 * m + 2) / 5 + 1)
    }

    /// 0 is Monday.
    static func weekday(_ number: Int) -> Int { modulo(number + 3, 7) }

    /// Months since year 0, to count with them.
    static func month(_ number: Int) -> Int {
        let date = date(number)
        return date.year * 12 + date.month - 1
    }

    static func firstDay(ofMonth month: Int) -> Int { number(floorDivide(month, 12), modulo(month, 12) + 1, 1) }

    static func floorDivide(_ a: Int, _ b: Int) -> Int { a >= 0 ? a / b : -((-a + b - 1) / b) }
    static func modulo(_ a: Int, _ b: Int) -> Int { a - floorDivide(a, b) * b }
}

/// Turns moments into days and hours of the phone's time zone. Ask in order of time: the clock changes only twice
/// a year, so the zone is asked only then.
struct LocalClock {
    private let zone: TimeZone
    private var offset = 0
    private var from = Int.max
    private var until = Int.min

    init(_ zone: TimeZone) { self.zone = zone }

    /// `seconds`: since 1970.
    mutating func read(_ seconds: Int) -> (day: Int, hour: Int) {
        if seconds < from || seconds >= until {
            let date = Date(timeIntervalSince1970: Double(seconds))
            offset = zone.secondsFromGMT(for: date)
            from = seconds
            until = zone.nextDaylightSavingTimeTransition(after: date).map { Int($0.timeIntervalSince1970) } ?? .max
        }
        let local = seconds + offset
        let day = CivilDay.floorDivide(local, 86_400)
        return (day, (local - day * 86_400) / 3600)
    }
}
