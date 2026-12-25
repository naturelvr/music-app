import Foundation

/// Puts the changes of two devices together (LINUX.md, syncing 5, 6 and 10): both changes count; where there can be only
/// one answer the newest wins; deleted stays deleted. Works on the saved parts themselves (`LibraryParts`), so every
/// device does exactly the same.
enum SyncMerge {
    /// When single values were changed last, inside their part: `{"name": 788000000.5, "values.accent": …}`, seconds since
    /// 2001 like every date in the library. Versions that don't know it read past it.
    static let times = "times"
    private static let order = "order"

    /// As many as the app keeps (`HomeValues.History.maxStoredSongs`, `RecentSearches.maxCount`).
    static let mostHistory = 500
    static let mostSearches = 20

    private enum Kind {
        /// Fields where the newest counts.
        case fields
        case playlist, history, plays, imported, collections
        case list(Items)
        case picture
    }

    private struct Items {
        var key: String
        var date: String
        var most = Int.max
    }

    private static let liked = Items(key: "videoID", date: "likedAt")
    private static let saved = Items(key: "id", date: "savedAt")

    private static func kind(_ name: String) -> Kind {
        switch name {
        case "liked": .list(liked)
        case "searches": .list(Items(key: "videoID", date: "playedAt", most: mostSearches))
        case "collections": .collections
        case "history": .history
        case "profile-photo": .picture
        case _ where name.hasPrefix("cover:"): .picture
        case _ where name.hasPrefix("playlist:"): .playlist
        case _ where name.hasPrefix("plays:"): .plays
        case _ where name.hasPrefix("imported:"): .imported
        default: .fields
        }
    }

    /// Someone took it away, and that counts. The other parts are never deleted, only not there yet.
    private static func canBeDeleted(_ name: String) -> Bool {
        ["playlist:", "cover:", "imported:"].contains { name.hasPrefix($0) } || name == "profile-photo"
    }

    // MARK: A change here

    /// `new` as it is kept from now on: single values that differ from `old` (the part as it was here until now) get the
    /// time of their change. The very same bytes as `old` if nothing changed.
    static func stamped(_ name: String, old: Data?, new: Data?, at time: Date) -> Data? {
        guard let old, let new, old != new else { return new }
        let kind = kind(name)
        switch kind {
        case .picture, .plays: return new
        default: break
        }
        guard let before = SyncValue(old), var after = SyncValue(new) else { return new }
        var isStamped = false
        switch kind {
        case .fields, .playlist: isStamped = true
        default: break
        }
        guard isStamped else { return before == after ? old : new }

        var stamps = before[times]?.object ?? [:]
        after[times] = nil
        var plain = before
        plain[times] = nil
        if plain == after { return old }
        let (a, b) = (flat(plain), flat(after))
        for key in Set(a.keys).union(b.keys) where a[key] != b[key] {
            stamps[key] = .number(time.timeIntervalSinceReferenceDate)
        }
        if case .playlist = kind {
            stamps["songs"] = nil
            if isReordered(songs(after).map(\.key), since: songs(plain).map(\.key)) {
                stamps[order] = .number(time.timeIntervalSinceReferenceDate)
            }
        }
        if !stamps.isEmpty { after[times] = .object(stamps) }
        return after.data
    }

    // MARK: Two versions

    /// `base`: the last version both had, nil if there was none. Nil for `mine` or `theirs`: it isn't there (any more).
    static func merged(_ name: String, base: Data?, mine: Data?, theirs: Data?) -> Data? {
        if mine == theirs { return theirs }
        guard let mine, let theirs else {
            return base != nil && canBeDeleted(name) ? nil : mine ?? theirs
        }
        if let base {
            if mine == base { return theirs }
            if theirs == base { return mine }
        }
        let kind = kind(name)
        switch kind {
        // There is no time in a picture: the one saved last stays.
        case .picture: return mine
        case .plays: return lines(mine: mine, theirs: theirs)
        default: break
        }
        // What can't be read is never sent over what can.
        guard let b = SyncValue(theirs) else { return SyncValue(mine) == nil ? theirs : mine }
        guard let a = SyncValue(mine) else { return theirs }
        let old = SyncValue(base)
        let result: SyncValue = switch kind {
        case .fields: fields(old, a, b)
        case .playlist: playlist(old, a, b)
        case let .list(items): list(old, a, b, items)
        case .collections: collections(old, a, b)
        case .history: history(old, a, b)
        case .imported: imported(old, a, b)
        case .picture, .plays: a
        }
        return result == b ? theirs : result == a ? mine : result.data
    }

    // MARK: Fields

    /// `values` (the settings' own list) one by one, everything else as it is.
    private static func flat(_ value: SyncValue) -> [String: SyncValue] {
        var all: [String: SyncValue] = [:]
        for (key, field) in value.object ?? [:] where key != times {
            if key == "values", let inner = field.object {
                for (name, value) in inner { all["values." + name] = value }
            } else if field != .null {
                all[key] = field
            }
        }
        return all
    }

    private static func fields(_ base: SyncValue?, _ mine: SyncValue, _ theirs: SyncValue, but special: Set<String> = []) -> SyncValue {
        let (o, a, b) = (base.map(flat) ?? [:], flat(mine), flat(theirs))
        let (mineAt, theirsAt) = (mine[times]?.object ?? [:], theirs[times]?.object ?? [:])
        var all: [String: SyncValue] = [:], values: [String: SyncValue] = [:]
        for key in Set(a.keys).union(b.keys).subtracting(special) {
            let field: SyncValue? = if base == nil, a[key] == nil || b[key] == nil {
                a[key] ?? b[key]
            } else if a[key] == b[key] || (base != nil && a[key] == o[key]) {
                b[key]
            } else if base != nil, b[key] == o[key] {
                a[key]
            } else {
                (mineAt[key]?.double ?? 0) > (theirsAt[key]?.double ?? 0) ? a[key] : b[key]
            }
            if key.hasPrefix("values.") { values[String(key.dropFirst(7))] = field } else { all[key] = field }
        }
        if mine["values"] != nil || theirs["values"] != nil { all["values"] = .object(values) }
        let stamps = mineAt.merging(theirsAt) { ($0.double ?? 0) > ($1.double ?? 0) ? $0 : $1 }
        if !stamps.isEmpty { all[times] = .object(stamps) }
        return .object(all)
    }

    // MARK: Lists

    /// Each thing once, by its key.
    private static func byKey(_ list: [SyncValue], _ key: String) -> [String: SyncValue] {
        Dictionary(list.compactMap { item in item[key]?.text.map { ($0, item) } }) { first, _ in first }
    }

    private static func list(_ base: SyncValue?, _ mine: SyncValue, _ theirs: SyncValue, _ items: Items) -> SyncValue {
        let (a, b) = (mine.list ?? [], theirs.list ?? [])
        let (o, m, t) = (byKey(base?.list ?? [], items.key), byKey(a, items.key), byKey(b, items.key))
        func date(_ item: SyncValue?) -> Double { item?[items.date]?.double ?? 0 }
        return .list(sorted(theirs: b, mine: a, items) { key in
            switch (m[key], t[key]) {
            case let (mine?, theirs?):
                if mine == theirs || mine == o[key] { return theirs }
                if theirs == o[key] { return mine }
                return date(mine) > date(theirs) ? mine : theirs
            // The other one took it away, unless it was put in anew here.
            case let (only?, nil), let (nil, only?):
                return o[key] == nil || date(only) > date(o[key]) ? only : nil
            case (nil, nil):
                return nil
            }
        })
    }

    /// Newest first; of the same moment in the order they had.
    private static func sorted(theirs: [SyncValue], mine: [SyncValue], _ items: Items, _ item: (String) -> SyncValue?) -> [SyncValue] {
        var seen: Set<String> = []
        let all = (theirs + mine).compactMap { $0[items.key]?.text }.filter { seen.insert($0).inserted }.compactMap(item)
        return Array(all.enumerated().sorted { a, b in
            let (x, y) = (a.element[items.date]?.double ?? 0, b.element[items.date]?.double ?? 0)
            return x != y ? x > y : a.offset < b.offset
        }.map(\.element).prefix(items.most))
    }

    private static func collections(_ base: SyncValue?, _ mine: SyncValue, _ theirs: SyncValue) -> SyncValue {
        var all = theirs
        for key in Set((mine.object ?? [:]).keys).union((theirs.object ?? [:]).keys) {
            all[key] = list(base?[key], mine[key] ?? .list([]), theirs[key] ?? .list([]), saved)
        }
        return all
    }

    /// Plays of both are added up. Nothing is deleted here, the oldest only fall off the end.
    private static func history(_ base: SyncValue?, _ mine: SyncValue, _ theirs: SyncValue) -> SyncValue {
        let items = Items(key: "videoID", date: "lastPlayed", most: mostHistory)
        let (a, b) = (mine.list ?? [], theirs.list ?? [])
        let (o, m, t) = (byKey(base?.list ?? [], items.key), byKey(a, items.key), byKey(b, items.key))
        func count(_ item: SyncValue?) -> Int { Int(item?["playCount"]?.double ?? 0) }
        func new(_ item: SyncValue?, _ old: Int) -> Int {
            // Fewer than before: it had fallen off, and was counted from the start again.
            count(item) >= old ? count(item) - old : count(item)
        }
        return .list(sorted(theirs: b, mine: a, items) { key in
            guard let mine = m[key], let theirs = t[key] else { return m[key] ?? t[key] }
            var item = (mine[items.date]?.double ?? 0) > (theirs[items.date]?.double ?? 0) ? mine : theirs
            let old = count(o[key])
            // Without a version both had, the same plays may be in both.
            item["playCount"] = .whole(base == nil ? max(count(mine), count(theirs)) : old + new(mine, old) + new(theirs, old))
            return item
        })
    }

    // MARK: Playlists

    private struct Entry {
        let key: String
        let value: SyncValue
        var date: Double { value["addedAt"]?.double ?? 0 }
    }

    private static func songs(_ playlist: SyncValue?) -> [Entry] {
        var seen: Set<String> = []
        return (playlist?["songs"]?.list ?? []).compactMap { value in
            guard let key = value["song"]?["videoID"]?.text, seen.insert(key).inserted else { return nil }
            return Entry(key: key, value: value)
        }
    }

    /// Whether songs that are in both stand in another order.
    private static func isReordered(_ new: [String], since old: [String]) -> Bool {
        let (a, b) = (Set(new), Set(old))
        return new.filter(b.contains) != old.filter(a.contains)
    }

    private static func playlist(_ base: SyncValue?, _ mine: SyncValue, _ theirs: SyncValue) -> SyncValue {
        var all = fields(base, mine, theirs, but: ["songs"])
        let (o, a, b) = (songs(base), songs(mine), songs(theirs))
        let old = Dictionary(o.map { ($0.key, $0) }) { first, _ in first }
        func table(_ list: [Entry]) -> [String: Entry] { Dictionary(list.map { ($0.key, $0) }) { first, _ in first } }
        let (m, t) = (table(a), table(b))
        func kept(_ key: String) -> Entry? {
            switch (m[key], t[key]) {
            case let (mine?, theirs?): mine.value == old[key]?.value ? theirs : theirs.value == old[key]?.value ? mine : mine.date > theirs.date ? mine : theirs
            case let (only?, nil), let (nil, only?): old[key].map { only.date > $0.date } ?? true ? only : nil
            case (nil, nil): nil
            }
        }
        // The order of the one who changed it, or changed it last.
        let before = o.map(\.key)
        let isMine: Bool = switch (isReordered(a.map(\.key), since: before), isReordered(b.map(\.key), since: before)) {
        case (true, false): true
        case (true, true): (mine[times]?[order]?.double ?? 0) > (theirs[times]?[order]?.double ?? 0)
        default: false
        }
        let (first, second) = isMine ? (a, b) : (b, a)
        var result = first.compactMap { kept($0.key) }
        var places = Set(result.map(\.key))
        // The other one's new songs come after the song they stood under there, at the top if there was none.
        var above: String?
        for entry in second {
            if let song = kept(entry.key), places.insert(entry.key).inserted {
                let place = above.flatMap { key in result.firstIndex { $0.key == key } }.map { $0 + 1 } ?? 0
                result.insert(song, at: place)
            }
            if places.contains(entry.key) { above = entry.key }
        }
        all["songs"] = .list(result.map(\.value))
        return all
    }

    // MARK: Plays

    /// Lines are only ever added.
    private static func lines(mine: Data, theirs: Data) -> Data {
        let text = String(decoding: theirs, as: UTF8.self)
        var seen = Set(text.split(separator: "\n"))
        let more = String(decoding: mine, as: UTF8.self).split(separator: "\n").filter { seen.insert($0).inserted }
        guard !more.isEmpty else { return theirs }
        return Data((text + (text.isEmpty || text.hasSuffix("\n") ? "" : "\n") + more.joined(separator: "\n") + "\n").utf8)
    }

    /// The history from another service (`ImportedPlays`): songs, and for each play four numbers of 32 bits.
    private static func imported(_ base: SyncValue?, _ mine: SyncValue, _ theirs: SyncValue) -> SyncValue {
        struct Play: Hashable {
            let song: SyncValue
            let numbers: [Int32]
        }
        func plays(_ part: SyncValue?) -> [Play] {
            guard let songs = part?["songs"]?.list, let data = part?["numbers"]?.text.flatMap({ Data(base64Encoded: $0) }) else { return [] }
            let numbers = data.withUnsafeBytes { raw in
                (0..<raw.count / 4).map { Int32(littleEndian: raw.loadUnaligned(fromByteOffset: $0 * 4, as: Int32.self)) }
            }
            return stride(from: 0, to: numbers.count - numbers.count % 4, by: 4).compactMap { i in
                songs.indices.contains(Int(numbers[i])) ? Play(song: songs[Int(numbers[i])], numbers: Array(numbers[(i + 1)..<(i + 4)])) : nil
            }
        }
        let (o, a, b) = (Set(plays(base)), plays(mine), plays(theirs))
        let (m, t) = (Set(a), Set(b))
        var seen: Set<Play> = [], places: [SyncValue: Int] = [:], songs: [SyncValue] = [], numbers: [Int32] = []
        let all = (b + a).filter { seen.insert($0).inserted && ((m.contains($0) && t.contains($0)) || !o.contains($0)) }
        for (_, play) in all.enumerated().sorted(by: { ($0.element.numbers[0], $0.offset) < ($1.element.numbers[0], $1.offset) }) {
            let place = places[play.song] ?? songs.count
            if place == songs.count {
                songs.append(play.song)
                places[play.song] = place
            }
            numbers += [Int32(place)] + play.numbers
        }
        var result = theirs
        result["songs"] = .list(songs)
        result["numbers"] = .text(numbers.map(\.littleEndian).withUnsafeBytes { Data($0) }.base64EncodedString())
        return result
    }
}

/// Every play is one line in a log on each device. Each device sends only its own lines, in parts with its name:
/// `plays:1a2b3c4d:0001`. The parts from before syncing (`plays:0001`) stay as they are.
enum SyncPlays {
    static let linesInPart = 1000

    /// The start of the device's own ID.
    static func name(of device: UUID) -> String { String(device.uuidString.lowercased().prefix(8)) }

    static func isOwn(_ part: String, _ device: String) -> Bool { part.hasPrefix("plays:" + device + ":") }

    /// The parts this device sends: the lines of its log that are in nobody else's part.
    static func own(log: String, others: [String], device: String) -> [String: String] {
        var known: Set<Substring> = []
        for text in others { known.formUnion(text.split(separator: "\n")) }
        let lines = log.split(separator: "\n").filter { !known.contains($0) }
        var parts: [String: String] = [:]
        for start in stride(from: 0, to: lines.count, by: linesInPart) {
            let number = String(start / linesInPart + 1)
            parts["plays:\(device):" + String(repeating: "0", count: max(4 - number.count, 0)) + number] =
                lines[start..<min(start + linesInPart, lines.count)].joined(separator: "\n") + "\n"
        }
        return parts
    }

    /// The lines of others that aren't in the log here yet.
    static func missing(in log: String, from others: [String]) -> [String] {
        var seen = Set(log.split(separator: "\n"))
        return others.flatMap { $0.split(separator: "\n") }.filter { seen.insert($0).inserted }.map(String.init)
    }
}
