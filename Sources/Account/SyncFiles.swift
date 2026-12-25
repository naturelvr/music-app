import Foundation

/// What this iPhone knows of the account's library, on the disk (0.58.0): `library-sync` in Application Support. Also its
/// own copies of the library, to put something lost back from.
actor SyncFiles {
    struct Kept: Sendable {
        var desk: SyncDesk
        var savedAt: Date?
        /// Whose library it is.
        var owner: String?
    }

    enum Read: Sendable {
        case kept(Kept)
        case missing
        /// The iPhone wasn't unlocked since it was started.
        case locked
    }

    private struct Index: Codable {
        struct Part: Codable {
            var number: Int
            /// Files: the last version both had, and the one changed here.
            var base: String?
            var mine: String?
            var isChanged: Bool
        }
        var number: Int?
        var savedAt: Date?
        var owner: String?
        var here: [String: String]
        var parts: [String: Part]
    }

    private let folder = URL.applicationSupportDirectory.appending(path: "library-sync", directoryHint: .isDirectory)
    private var indexFile: URL { folder.appending(path: "index.json") }
    private var copies: URL { folder.appending(path: "copies", directoryHint: .isDirectory) }
    /// As it is on the disk.
    private var stored = SyncBook()
    private var parts: [String: Index.Part] = [:]

    func load() -> Read {
        let data: Data
        do {
            data = try Data(contentsOf: indexFile)
        } catch {
            return FileManager.default.fileExists(atPath: indexFile.path(percentEncoded: false)) ? .locked : .missing
        }
        guard let index = try? JSONDecoder().decode(Index.self, from: data) else { return .missing }
        var desk = SyncDesk(here: index.here, number: index.number)
        for (name, part) in index.parts {
            let base = part.base.map { try? Data(contentsOf: folder.appending(path: $0)) }
            let mine = part.mine.map { try? Data(contentsOf: folder.appending(path: $0)) }
            // A lost file: the part is fetched again, and what is in the list here is put together with it.
            if case .some(.none) = base { desk.forget(name); continue }
            if case .some(.none) = mine { desk.forget(name); continue }
            desk.book.parts[name] = SyncBook.Part(number: part.number, base: base ?? nil, mine: mine ?? nil, isChanged: part.isChanged)
            parts[name] = part
        }
        stored = desk.book
        return .kept(Kept(desk: desk, savedAt: index.savedAt, owner: index.owner))
    }

    /// New files first, then the index, then the old ones go: closed at any moment, either the old state or the new one is
    /// there. Returns what went wrong.
    func save(_ desk: SyncDesk, savedAt: Date?, owner: String?) -> String? {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var new = parts
            for name in Set(stored.parts.keys).union(desk.book.parts.keys) where stored.parts[name] != desk.book.parts[name] {
                guard let part = desk.book.parts[name] else {
                    new[name] = nil
                    continue
                }
                new[name] = Index.Part(number: part.number, base: try write(part.base, name), mine: try write(part.mine, name), isChanged: part.isChanged)
            }
            let index = Index(number: desk.number, savedAt: savedAt, owner: owner, here: desk.here, parts: new)
            try JSONEncoder().encode(index).write(to: indexFile, options: .atomic)
            let used = Set(new.values.flatMap { [$0.base, $0.mine] }.compactMap { $0 })
            let old = Set(parts.values.flatMap { [$0.base, $0.mine] }.compactMap { $0 }).subtracting(used)
            parts = new
            stored = desk.book
            for file in old { try? FileManager.default.removeItem(at: folder.appending(path: file)) }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private func write(_ data: Data?, _ name: String) throws -> String? {
        guard let data else { return nil }
        let file = Self.file(name) + "." + LibraryParcel.hash(data)
        let url = folder.appending(path: file)
        // The name says what is in it.
        if !FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { try data.write(to: url, options: .atomic) }
        return file
    }

    private static func file(_ name: String) -> String { name.replacing(":", with: "-") }

    /// Signed out: everything goes, also the copies.
    func clear() {
        stored = SyncBook()
        parts = [:]
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: The iPhone's own copies

    private static let daysKept = 7

    /// From before anything was put together (`LINUX.md`, syncing 14). Never written over.
    func keepFirst(_ name: String, _ contents: [String: Data]) -> String? {
        guard !contents.isEmpty else { return nil }
        return make(name) { begun in
            for (part, data) in contents { try data.write(to: begun.appending(path: Self.file(part) + Self.ending(part))) }
        }
    }

    /// One a day for the last seven days Vela was used. The files are the same ones under a second name, so a copy takes no
    /// room until something changes.
    func keepToday(now: Date = Date()) -> String? {
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        let problem = make(day.string(from: now)) { begun in
            for (name, part) in parts {
                guard let file = part.isChanged ? part.mine : part.base else { continue }
                try FileManager.default.linkItem(at: folder.appending(path: file), to: begun.appending(path: Self.file(name) + Self.ending(name)))
            }
        }
        let days = names().filter { $0.first?.isNumber == true }
        for old in days.dropLast(Self.daysKept) { try? FileManager.default.removeItem(at: copies.appending(path: old)) }
        return problem
    }

    private func names() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: copies.path(percentEncoded: false))) ?? []).filter { !$0.hasPrefix(".") }.sorted()
    }

    private static func ending(_ name: String) -> String {
        LibraryParcel.isPicture(name) ? ".jpg" : name.hasPrefix("plays:") ? ".jsonl" : ".json"
    }

    private func make(_ name: String, _ fill: (URL) throws -> Void) -> String? {
        let manager = FileManager.default, target = copies.appending(path: name, directoryHint: .isDirectory)
        guard !manager.fileExists(atPath: target.path(percentEncoded: false)) else { return nil }
        // Under another name until it is whole.
        let begun = copies.appending(path: ".begun", directoryHint: .isDirectory)
        try? manager.removeItem(at: begun)
        do {
            try manager.createDirectory(at: begun, withIntermediateDirectories: true)
            try fill(begun)
            try manager.moveItem(at: begun, to: target)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
