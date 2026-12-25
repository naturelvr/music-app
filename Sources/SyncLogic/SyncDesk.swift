import Foundation

/// Between the app's own lists and the `SyncBook`, for a device that keeps its library in lists of its own (the iPhone).
/// A list may write a part differently than it came: another order of fields, or without a field it doesn't know. Only what
/// was changed in the list itself is a change, so what it wrote last is remembered.
struct SyncDesk: Equatable, Sendable {
    /// A part as a list has it now.
    struct Here: Equatable, Sendable {
        let data: Data
        let hash: String
    }

    var book = SyncBook()
    /// The hash of each part as the lists had it when they were looked at, or got it, last.
    var here: [String: String] = [:]
    /// The library's number when everything was fetched last; nil: something is still to be fetched.
    var number: Int?

    /// Looks at the lists. `isLookedAt`: a part that isn't among `now` although it was looked at is gone.
    /// True: something was changed there.
    @discardableResult
    mutating func look(_ now: [String: Here], at time: Date = Date(), isLookedAt: (String) -> Bool) -> Bool {
        var isChanged = false
        for (name, part) in now where here[name] != part.hash {
            here[name] = part.hash
            if book.change(name, to: part.data, at: time) { isChanged = true }
        }
        for name in Array(here.keys) where now[name] == nil && SyncMerge.canBeDeleted(name) && isLookedAt(name) {
            here[name] = nil
            if book.change(name, to: nil, at: time) { isChanged = true }
        }
        return isChanged
    }

    /// The first time after a version that didn't sync: what is on the server as this device saved it is the version both
    /// had. `saved`: the hashes from then. Without this nothing deleted since could be told from something new.
    mutating func adopt(_ came: [String: (data: Data, number: Int)], saved: [String: String], hash: (Data) -> String, at time: Date = Date()) {
        for (name, part) in came {
            guard let old = saved[name], old == hash(part.data), book.parts[name]?.base == nil else { continue }
            let mine = book[name]
            book.parts[name] = SyncBook.Part(number: part.number, base: part.data)
            if let mine {
                book.change(name, to: mine, at: time)
            } else if SyncMerge.canBeDeleted(name) {
                book.change(name, to: nil, at: time)
            }
        }
    }

    /// What was known of it is lost: it is fetched again, and what the list has is put together with it.
    mutating func forget(_ name: String) {
        book.parts[name] = nil
        here[name] = nil
        number = nil
    }

    /// Puts what came together with what was changed here. The names whose contents are others now: the lists get them,
    /// and what they then have is said with `took`.
    mutating func take(_ server: [String: Int], _ came: [String: (data: Data, number: Int)]) -> Set<String> {
        book.take(server, came)
    }

    /// A list has this part now; nil: no more.
    mutating func took(_ name: String, _ hash: String?) { here[name] = hash }

    /// The server took them. Did somebody else save in between, everything is fetched again.
    mutating func sent(_ all: [SyncBook.Send], number new: Int) {
        book.sent(all, number: new)
        number = number.map { $0 + 1 } == new ? new : nil
    }
}

extension SyncPlays {
    /// Lines in this device's own parts that its log has no more: the log was lost.
    static func lost(from log: String, own parts: [String]) -> [String] { missing(in: log, from: parts) }
}
