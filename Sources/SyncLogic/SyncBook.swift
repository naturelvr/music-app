import Foundation

/// What a device knows about every part: the last version it had in common with the server, that version's number, and
/// what was changed here since. One round: `wanted`, fetch those, `take`, send `toSend` in one go; if the server says it is
/// newer there, again from the start; else `sent`.
struct SyncBook: Equatable, Sendable {
    struct Part: Equatable, Sendable {
        /// 0: not on the server.
        var number = 0
        var base: Data?
        /// Only counts if `isChanged`; nil: deleted here.
        var mine: Data?
        var isChanged = false

        var contents: Data? { isChanged ? mine : base }
    }

    struct Send: Equatable, Sendable {
        let name: String
        /// Nil: delete it.
        let data: Data?
        /// The version it was made from. The server refuses it if it has another one.
        let on: Int
    }

    var parts: [String: Part] = [:]

    subscript(_ name: String) -> Data? { parts[name]?.contents }
    var names: [String] { parts.filter { $0.value.contents != nil }.keys.sorted() }
    var hasChanges: Bool { parts.values.contains(where: \.isChanged) }

    // MARK: Here

    /// The part as it is here now; nil: deleted. False: it was like that already.
    @discardableResult
    mutating func change(_ name: String, to new: Data?, at time: Date = Date()) -> Bool {
        var part = parts[name] ?? Part()
        let old = part.contents
        let new = SyncMerge.stamped(name, old: old, new: new, at: time)
        guard new != old else { return false }
        part.mine = new
        part.isChanged = true
        settle(name, part)
        return true
    }

    /// Changed back, or deleted before anybody knew it: nothing to send.
    private mutating func settle(_ name: String, _ part: Part) {
        var part = part
        if part.isChanged, part.mine == part.base {
            part.isChanged = false
            part.mine = nil
        }
        parts[name] = part.contents == nil && !part.isChanged ? nil : part
    }

    // MARK: From the server

    /// The parts to fetch. `server`: every part there with its number.
    func wanted(_ server: [String: Int]) -> [String] {
        server.filter { (parts[$0.key]?.number ?? 0) != $0.value }.keys.sorted()
    }

    /// Puts what came together with what was changed here. A part that was wanted but didn't come waits for the next round.
    /// Returns the names whose contents are others now.
    @discardableResult
    mutating func take(_ server: [String: Int], _ came: [String: (data: Data, number: Int)]) -> Set<String> {
        var changed: Set<String> = []
        func arrive(_ name: String, _ theirs: Data?, _ number: Int, in book: inout SyncBook) {
            var part = book.parts[name] ?? Part()
            let before = part.contents
            let merged = part.isChanged ? SyncMerge.merged(name, base: part.base, mine: part.mine, theirs: theirs) : theirs
            part.base = theirs
            part.number = number
            part.mine = merged
            part.isChanged = true
            book.settle(name, part)
            if book[name] != before { changed.insert(name) }
        }
        for (name, new) in came { arrive(name, new.data, new.number, in: &self) }
        for (name, part) in parts where part.number > 0 && server[name] == nil && came[name] == nil { arrive(name, nil, 0, in: &self) }
        // A photo picked for a playlist that was deleted meanwhile.
        for name in parts.keys where name.hasPrefix("cover:") {
            let playlist = "playlist:" + name.dropFirst(6)
            if self[name] != nil, self[playlist] == nil, server[playlist] == nil, change(name, to: nil) { changed.insert(name) }
        }
        return changed
    }

    // MARK: To the server

    var toSend: [Send] {
        parts.filter(\.value.isChanged).map { Send(name: $0.key, data: $0.value.mine, on: $0.value.number) }.sorted { $0.name < $1.name }
    }

    /// The server took them, under this number. What changed here in the meantime stays to be sent.
    mutating func sent(_ all: [Send], number: Int) {
        for one in all {
            var part = parts[one.name] ?? Part()
            let now = part.contents
            part.base = one.data
            part.number = one.data == nil ? 0 : number
            part.mine = now
            part.isChanged = true
            settle(one.name, part)
        }
    }
}
