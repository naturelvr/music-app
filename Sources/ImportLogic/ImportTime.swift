import Foundation

/// The times in the services' files, as seconds since 1970. All are in UTC unless they name another offset.
enum ImportTime {
    /// "2024-05-14T18:22:31.123Z", "2024-05-14 18:22", "2024-05-14", "20240514".
    static func seconds(_ text: String) -> Int? {
        let bytes = Array(text.utf8)
        func number(_ start: Int, _ length: Int) -> Int? {
            guard start + length <= bytes.count else { return nil }
            var value = 0
            for byte in bytes[start..<(start + length)] {
                guard (48...57).contains(byte) else { return nil }
                value = value * 10 + Int(byte - 48)
            }
            return value
        }
        func at(_ place: Int, _ characters: String) -> Bool {
            place < bytes.count && characters.utf8.contains(bytes[place])
        }
        if bytes.count == 8, let year = number(0, 4), let month = number(4, 2), let day = number(6, 2) {
            return midnight(year, month, day)
        }
        guard let year = number(0, 4), at(4, "-"), let month = number(5, 2), at(7, "-"), let day = number(8, 2),
              var time = midnight(year, month, day) else { return nil }
        guard at(10, "T "), let hour = number(11, 2), at(13, ":"), let minute = number(14, 2),
              hour < 24, minute < 60 else { return time }
        time += hour * 3600 + minute * 60
        var place = 16
        if at(place, ":"), let second = number(place + 1, 2) {
            time += min(second, 59)
            place += 3
        }
        if at(place, ".,") {
            place += 1
            while place < bytes.count, (48...57).contains(bytes[place]) { place += 1 }
        }
        if at(place, "+-"), let hours = number(place + 1, 2) {
            let minutes = number(place + (at(place + 3, ":") ? 4 : 3), 2) ?? 0
            let offset = hours * 3600 + minutes * 60
            time += bytes[place] == UInt8(ascii: "+") ? -offset : offset
        }
        return time
    }

    /// Days since 1970 of a date in the Gregorian calendar, without `Calendar`: 100,000 plays take no time.
    private static func midnight(_ year: Int, _ month: Int, _ day: Int) -> Int? {
        guard (1970...2200).contains(year), (1...12).contains(month), (1...31).contains(day) else { return nil }
        // The year starts in March, so the leap day is its last.
        let y = month <= 2 ? year - 1 : year
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let days = y * 365 + y / 4 - y / 100 + y / 400 + dayOfYear - 719_468
        return days * 86_400
    }
}
