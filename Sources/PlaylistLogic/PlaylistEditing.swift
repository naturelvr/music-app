import Foundation

/// Adding and removing songs in a playlist's ordered list (Flows 3-5). Pure; tested on Ubuntu.
/// Items are identified by a key (the video id). A playlist never holds a song twice.
enum PlaylistEditing {
    /// Adds `item` at the top (newest added first). Already there: the list is unchanged and
    /// `added` is false (the UI shows the "already there" check, nothing else).
    static func adding<T>(_ item: T, to list: [T], key: (T) -> String) -> (list: [T], added: Bool) {
        let id = key(item)
        guard !list.contains(where: { key($0) == id }) else { return (list, false) }
        return ([item] + list, true)
    }

    /// Adds several items at the top in their given order (picker with a whole list), skipping
    /// any already there and repeats within `items`. Returns how many were added.
    static func addingAll<T>(_ items: [T], to list: [T], key: (T) -> String) -> (list: [T], added: Int) {
        var seen = Set(list.map(key))
        var fresh: [T] = []
        for item in items where seen.insert(key(item)).inserted {
            fresh.append(item)
        }
        return (fresh + list, fresh.count)
    }

    /// Removes every entry with `id` (there is at most one). `removed` is false if none was there.
    static func removing<T>(_ id: String, from list: [T], key: (T) -> String) -> (list: [T], removed: Bool) {
        let kept = list.filter { key($0) != id }
        return (kept, kept.count != list.count)
    }

    /// Whether the list already holds `id` (the "+" shows the accent check then; Add sheet,
    /// picker).
    static func contains<T>(_ id: String, in list: [T], key: (T) -> String) -> Bool {
        list.contains { key($0) == id }
    }

    /// Drops later duplicates (keeps the first of each key), e.g. when loading an old file.
    static func deduplicated<T>(_ list: [T], key: (T) -> String) -> [T] {
        var seen = Set<String>()
        return list.filter { seen.insert(key($0)).inserted }
    }
}

/// The playlist cover (Library rows/grid, playlist header). Pure; tested on Ubuntu.
enum CollageSelection: Equatable {
    /// No songs (or no song has a cover): the neutral placeholder.
    case placeholder
    /// Fewer than four distinct covers: the first song's cover alone.
    case single(String)
    /// 2 x 2: the first four distinct covers, in playlist order.
    case grid([String])

    /// `covers`: each song's cover URL string in playlist order (nil = none).
    static func make(covers: some Collection<String?>) -> CollageSelection {
        var distinct: [String] = []
        for case let url? in covers where !distinct.contains(url) {
            distinct.append(url)
            if distinct.count == 4 { return .grid(distinct) }
        }
        // The first song's cover alone; if the first song has none, the first cover there is.
        if let first = covers.first ?? nil { return .single(first) }
        if let any = distinct.first { return .single(any) }
        return .placeholder
    }
}

/// Playlist length text under the title. Pure; tested on Ubuntu.
enum DurationText {
    /// "3:34" -> 214, "1:02:03" -> 3723; anything else -> nil.
    static func seconds(from text: String?) -> Int? {
        guard let text, !text.isEmpty else { return nil }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var total = 0
        for part in parts {
            guard let n = Int(part), n >= 0 else { return nil }
            total = total * 60 + n
        }
        return total
    }

    /// Total of the songs' lengths: "0 min", "45 min", "2h 32m" (the boards' forms).
    /// Seconds are rounded to whole minutes; songs without a length count as 0.
    static func total(_ durations: [String?]) -> String {
        format(seconds: totalSeconds(durations))
    }

    /// English form (tests, debug). The screen uses `parts` with localised strings.
    static func format(seconds: Int) -> String {
        let p = parts(seconds: seconds)
        return p.hours == 0 ? "\(p.minutes) min" : "\(p.hours)h \(p.minutes)m"
    }

    /// Whole minutes (rounded); hours split off from 60 minutes on.
    static func parts(seconds: Int) -> (hours: Int, minutes: Int) {
        let minutes = Int((Double(max(seconds, 0)) / 60).rounded())
        return minutes < 60 ? (0, minutes) : (minutes / 60, minutes % 60)
    }

    static func totalSeconds(_ durations: [String?]) -> Int {
        durations.compactMap { Self.seconds(from: $0) }.reduce(0, +)
    }
}
