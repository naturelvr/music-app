import Foundation

/// The library on this laptop and on the server, away from the main thread (LINUX.md, syncing). Everything that changes it
/// comes in through `work`, one after the other. As long as an iPhone from before syncing saves to the account it is only read.
actor Shelf {
    /// What the library holds, read.
    struct Contents: Sendable {
        var name: String?
        var photo: URL?
        /// Newest first, like everything here.
        var liked: [LikedSongs.Entry] = []
        var artists: [SavedArtist] = []
        var albums: [SavedAlbum] = []
        var saved: [SavedPlaylist] = []
        var playlists: [Playlist] = []
        /// Photos picked for playlists.
        var covers: [UUID: URL] = [:]
        var history: [PlayHistory.Entry] = []
        var searches: [RecentSearch]?
        var settings: SyncValue?
        /// The plays from other services: how many count, and from when to when.
        var imported: [ImportService: ImportedLine] = [:]
        fileprivate var plays: [String: String] = [:]
        /// Every play, one a line.
        var playLines: String { plays.sorted { $0.key < $1.key }.map(\.value).joined() }
    }

    struct ImportedLine: Sendable {
        let plays: Int
        let span: ClosedRange<Date>?
    }

    struct News: Sendable {
        var contents: Contents
        /// The parts that are others now.
        var names: Set<String>
        var canChange: Bool
        /// It was changed here and has to be saved, so many seconds from now.
        var delay: TimeInterval?
        /// Counts sign-outs.
        var round: Int
        var number: Int
    }

    private struct Index: Codable {
        struct Part: Codable {
            var number: Int
            /// Files: the last version in common with the server, and the one changed here.
            var base: String?
            var mine: String?
            var isChanged: Bool
        }
        /// Names the plays of this laptop. A new one with each sign-in.
        var device = UUID()
        /// The account is switched over to syncing.
        var syncs = false
        /// The library's number when everything was fetched last.
        var number: Int?
        var parts: [String: Part] = [:]
        /// Nil: a copy from before imported plays were fetched too.
        var hasImported: Bool?
    }

    /// Part 3's copy, only for looking at.
    private struct OldIndex: Decodable {
        struct Part: Decodable { var savedAt, file: String }
        var parts: [String: Part]
    }

    private struct Files {
        var base: (data: Data, file: String)?
        var mine: (data: Data, file: String)?
    }

    nonisolated let news: AsyncStream<News>
    private nonisolated let tell: AsyncStream<News>.Continuation
    private nonisolated let work: AsyncStream<@Sendable (isolated Shelf) -> Void>.Continuation
    private nonisolated let folder: URL
    private var index = Index()
    private var book = SyncBook()
    private var files: [String: Files] = [:]
    private var contents = Contents()
    /// Counts sign-outs: what was asked before one doesn't come in after it.
    private var round = 0
    private var working: Task<Result<Void, ServerProblem>, Never>?

    init(folder: URL) {
        self.folder = folder.appending(path: "library", directoryHint: .isDirectory)
        (news, tell) = AsyncStream.makeStream()
        let (stream, work) = AsyncStream.makeStream(of: (@Sendable (isolated Shelf) -> Void).self)
        self.work = work
        Task { for await one in stream { await one(self) } }
    }

    /// In the order they are asked for.
    nonisolated func perform(_ one: @escaping @Sendable (isolated Shelf) -> Void) { work.yield(one) }

    /// Everything asked for until now is done and on the disk.
    nonisolated func settled() async {
        await withCheckedContinuation { continuation in perform { _ in continuation.resume() } }
    }

    var device: UUID { index.device }
    var syncs: Bool { index.syncs }
    var hasChanges: Bool { index.syncs && book.hasChanges }

    // MARK: On the disk

    private var indexFile: URL { folder.appending(path: "index.json") }

    /// False: there is no copy, or it can't be read.
    func load() -> Bool {
        guard let data = try? Data(contentsOf: indexFile) else { return false }
        if let new = try? JSONDecoder().decode(Index.self, from: data) {
            index = new
        } else if let old = try? JSONDecoder().decode(OldIndex.self, from: data) {
            index = Index(parts: old.parts.mapValues { Index.Part(number: Self.stamp($0.savedAt) ?? 0, base: $0.file, mine: nil, isChanged: false) })
        } else {
            return false
        }
        func open(_ file: String?) -> (data: Data, file: String)? {
            file.flatMap { file in (try? Data(contentsOf: folder.appending(path: file))).map { ($0, file) } }
        }
        var isWhole = true
        for (name, part) in index.parts {
            let here = Files(base: open(part.base), mine: open(part.mine))
            // A lost file: the server's part comes again.
            guard (part.base == nil || here.base != nil) && (part.mine == nil || here.mine != nil) else {
                Log.write("library: \(name) is lost")
                isWhole = false
                continue
            }
            files[name] = here
            book.parts[name] = SyncBook.Part(number: part.number, base: here.base?.data, mine: here.mine?.data, isChanged: part.isChanged)
        }
        if !isWhole || index.hasImported != true { index.number = nil }
        for name in book.parts.keys { read(name) }
        sort()
        if index.syncs { copyIfDue() }
        post(Set(book.parts.keys))
        return true
    }

    /// Writes these parts and what is known of all. Files never change: another version is another file, so that the window
    /// sees other pictures, and a crash leaves either the old state or the new one.
    private func store(_ names: some Sequence<String>) {
        Private.makeFolder(folder)
        var old: [String] = []
        for name in names {
            let before = files[name] ?? Files(), part = book.parts[name]
            func file(_ data: Data?) -> (data: Data, file: String)? {
                guard let data else { return nil }
                for known in [before.base, before.mine] { if let known, known.data == data { return known } }
                let hash = Packing.sha256(data).prefix(8).map { String(format: "%02x", $0) }.joined()
                let file = name.replacingOccurrences(of: ":", with: "-") + "." + hash
                Private.write(data, to: folder.appending(path: file))
                return (data, file)
            }
            let new = Files(base: file(part?.base), mine: file(part?.mine))
            let kept = [new.base?.file, new.mine?.file]
            old += [before.base?.file, before.mine?.file].compactMap { $0 }.filter { !kept.contains($0) }
            files[name] = part == nil ? nil : new
            index.parts[name] = part.map { Index.Part(number: $0.number, base: new.base?.file, mine: new.mine?.file, isChanged: $0.isChanged) }
        }
        if let data = try? JSONEncoder().encode(index) { Private.write(data, to: indexFile) }
        for file in old { try? FileManager.default.removeItem(at: folder.appending(path: file)) }
    }

    /// Signed out, or someone else signs in.
    func clear() {
        round += 1
        working?.cancel()
        index = Index()
        book = SyncBook()
        files = [:]
        contents = Contents()
        try? FileManager.default.removeItem(at: folder)
        post([])
    }

    private(set) var lastNews = 0

    private func post(_ names: Set<String>, delay: TimeInterval? = nil) {
        lastNews += 1
        tell.yield(News(contents: contents, names: names, canChange: index.syncs, delay: delay, round: round, number: lastNews))
    }

    // MARK: The laptop's own copies

    private static let copiesKept = 7

    /// One a day for a week, and one from before this laptop changed anything (decision 14). The files are the same ones a
    /// second time under another name, so a copy takes no room until something changes.
    private func copyIfDue() {
        guard !book.names.isEmpty else { return }
        let manager = FileManager.default, copies = folder.appending(path: "copies", directoryHint: .isDirectory)
        func copy(_ name: String) {
            let target = copies.appending(path: name, directoryHint: .isDirectory)
            guard !manager.fileExists(atPath: target.path) else { return }
            // Under another name until it is whole.
            let begun = copies.appending(path: ".begun", directoryHint: .isDirectory)
            try? manager.removeItem(at: begun)
            Private.makeFolder(begun)
            for (name, part) in files {
                guard let file = (book.parts[name]?.isChanged == true ? part.mine : part.base)?.file else { continue }
                let end = Packing.isPicture(name) ? ".jpg" : name.hasPrefix("plays:") ? ".jsonl" : ".json"
                do {
                    try manager.linkItem(at: folder.appending(path: file), to: begun.appending(path: name.replacingOccurrences(of: ":", with: "-") + end))
                } catch {
                    return Log.write("library: no copy: \(error)")
                }
            }
            try? manager.moveItem(at: begun, to: target)
        }
        Private.makeFolder(copies)
        copy("first")
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        copy(day.string(from: .now))
        let days = ((try? manager.contentsOfDirectory(atPath: copies.path)) ?? []).filter { $0.first?.isNumber == true }.sorted()
        for old in days.dropLast(Self.copiesKept) { try? manager.removeItem(at: copies.appending(path: old)) }
    }

    // MARK: Reading the parts

    /// `contents` as the part is now.
    private func read(_ name: String) {
        struct Profile: Decodable { var name: String? }
        struct Collections: Decodable {
            var artists: [SavedArtist]?
            var albums: [SavedAlbum]?
            var playlists: [SavedPlaylist]?
        }
        let data = book[name]
        func value<Value: Decodable>(_ type: Value.Type) -> Value? {
            guard let data else { return nil }
            let value = try? JSONDecoder().decode(type, from: data)
            if value == nil { Log.write("library: \(name) can't be read") }
            return value
        }
        /// The window shows pictures from their files.
        var file: URL? {
            guard let data else { return nil }
            let known = files[name].flatMap { [$0.mine, $0.base].compactMap { $0 }.first { $0.data == data } }
            return known.map { folder.appending(path: $0.file) }
        }
        switch LibraryKind.of(name) {
        case .profile:
            if name == LibraryParts.photo { contents.photo = file } else { contents.name = value(Profile.self)?.name.flatMap(ProfileRules.cleaned) }
        case .liked:
            contents.liked = (value([LikedSongs.Entry].self) ?? []).sorted { $0.likedAt > $1.likedAt }
        case .collections:
            let all = value(Collections.self)
            (contents.artists, contents.albums, contents.saved) = (all?.artists ?? [], all?.albums ?? [], all?.playlists ?? [])
        case .history:
            contents.history = (value([PlayHistory.Entry].self) ?? []).sorted { $0.lastPlayed > $1.lastPlayed }
        case .plays:
            contents.plays[name] = data.map { String(decoding: $0, as: UTF8.self) }
        case .playlists:
            if let id = LibraryParts.coverID(name) {
                contents.covers[id] = file
            } else if let id = UUID(uuidString: String(name.dropFirst(9))) {
                contents.playlists.removeAll { $0.id == id }
                if let playlist = value(Playlist.self) { contents.playlists.append(playlist) }
            }
        case .settings: contents.settings = SyncValue(data)
        case .searches: contents.searches = value([RecentSearch].self)
        case .imported:
            guard let service = ImportService.allCases.first(where: { LibraryParts.imported($0.rawValue) == name }) else { break }
            contents.imported[service] = value(ImportedPlays.self).map { ImportedLine(plays: $0.counted, span: $0.span) }
        case nil: break
        }
    }

    private func sort() { contents.playlists.sort { $0.createdAt > $1.createdAt } }

    // MARK: Changes made here

    /// `change` gets the part as it is and gives it as it should be; nil: it goes.
    func edit(_ name: String, _ change: (SyncValue?) -> SyncValue?) {
        guard index.syncs else { return }
        let old = book[name], value = SyncValue(old)
        // What can't be read stays as it is.
        guard old == nil || value != nil else { return Log.write("library: \(name) can't be changed") }
        put(name, change(value)?.data)
    }

    func put(_ name: String, _ data: Data?) {
        guard index.syncs, book.change(name, to: data) else { return }
        store([name])
        read(name)
        sort()
        post([name], delay: LibraryKind.of(name)?.delay)
    }

    /// Another line in this laptop's own log.
    func addPlay(_ line: String) {
        guard index.syncs else { return }
        let device = SyncPlays.name(of: index.device)
        let own = book.names.filter { SyncPlays.isOwn($0, device) }
        var name = own.last ?? "plays:\(device):0001", text = book[name].map { String(decoding: $0, as: UTF8.self) } ?? ""
        if text.utf8.count(where: { $0 == 0x0A }) >= SyncPlays.linesInPart {
            let number = String(own.count + 1)
            name = "plays:\(device):" + String(repeating: "0", count: max(4 - number.count, 0)) + number
            text = ""
        }
        put(name, Data((text + line + "\n").utf8))
    }

    // MARK: Import

    /// Adds what is missing, by the iPhone's rules: a playlist with the same name only gets the songs it lacks, each after the song
    /// before it. Gives the playlists' IDs.
    func addImported(_ lists: [ImportedList], at date: Date) -> [UUID?] {
        guard index.syncs else { return lists.map(\.playlistID) }
        let names = contents.playlists.map(\.name)
        var used: Set<UUID> = []
        return lists.enumerated().map { place, list in
            guard !list.songs.isEmpty else { return list.playlistID }
            let name = PlaylistNaming.finalName(typed: list.name, existing: names)
            let known = contents.playlists.first { $0.id == list.playlistID } ?? contents.playlists.first { $0.name == name && !used.contains($0.id) }
            let now = SyncValue.number(date.timeIntervalSinceReferenceDate)
            let songs = PlaylistEditing.deduplicated(list.songs, key: \.videoID).compactMap { song in
                SyncValue(of: song).map { (id: song.videoID, item: SyncValue.object(["song": $0, "addedAt": now])) }
            }
            // The first of the file stands on top in Library, which shows the newest first.
            let id = known?.id ?? UUID(), made = date.addingTimeInterval(Double(place) * -0.001)
            edit(LibraryParts.playlist(id)) { old in
                guard var playlist = old else {
                    return .object(["id": .text(id.uuidString), "name": .text(name), "createdAt": .number(made.timeIntervalSinceReferenceDate),
                                    "songs": .list(songs.map(\.item))])
                }
                let there = (playlist["songs"]?.list ?? []).map { (id: $0["song"]?["videoID"]?.text ?? "", item: $0) }
                let byID = Dictionary((there + songs).map { ($0.id, $0.item) }) { first, _ in first }
                let order = songs.map(\.id), merged = ImportJob.merged(order, order: order, into: there.map(\.id))
                if merged.count > there.count { playlist["songs"] = .list(merged.compactMap { byID[$0] }) }
                return playlist
            }
            used.insert(id)
            return id
        }
    }

    /// The missing ones, in their order. Without a date they come under the likes that are here, or, `besideOthers`, after the song
    /// before them in `songs`.
    func likeImported(_ songs: [(song: Song, likedAt: Date?)], besideOthers: Bool, now: Date) {
        let dates = Dictionary(contents.liked.map { ($0.videoID, $0.likedAt) }) { first, _ in first }
        var last = min(contents.liked.last?.likedAt ?? now, now)
        var fresh: [(date: Date, item: SyncValue)] = []
        for (song, likedAt) in songs {
            if let known = dates[song.videoID] {
                if besideOthers { last = known }
                continue
            }
            let date = min(likedAt ?? last.addingTimeInterval(-0.001), now)
            if likedAt == nil { last = date }
            fresh.append((date, Library.liked(song, at: date)))
        }
        guard !fresh.isEmpty else { return }
        edit(LibraryKind.liked.rawValue) { old in
            let all = (old?.list ?? []).map { (date: Date(timeIntervalSinceReferenceDate: $0["likedAt"]?.double ?? 0), item: $0) } + fresh
            return .list(all.enumerated().sorted { ($1.element.date, $0.offset) < ($0.element.date, $1.offset) }.map(\.element.item))
        }
    }

    /// Importing twice changes nothing.
    func addPlays(_ plays: ImportedPlays, from service: ImportService) {
        let name = LibraryParts.imported(service.rawValue), old = book[name]
        let before = old.flatMap { try? JSONDecoder().decode(ImportedPlays.self, from: $0) }
        guard old == nil || before != nil else { return Log.write("library: \(name) can't be changed") }
        var history = ImportedHistory()
        if let before { history.add(before, from: service) }
        guard history.add(plays, from: service) > 0, let all = history[service] else { return }
        put(name, try? JSONEncoder().encode(all))
    }

    // MARK: The server

    private static func isUsed(_ name: String, _ syncs: Bool) -> Bool {
        switch LibraryKind.of(name) {
        case .profile, .liked, .collections, .playlists, .history, .plays: true
        case .settings, .searches, .imported: syncs
        case nil: false
        }
    }

    private struct Row: Decodable, Sendable {
        let name: String
        var data: String?
        var number: Int?
        var saved_at: String?
        /// Before syncing the time takes the number's place.
        var version: Int? { number ?? saved_at.flatMap(Shelf.stamp) }
    }

    /// "2026-12-25T10:11:12.123+00:00" as 261225101112123000.
    private static func stamp(_ time: String) -> Int? {
        let parts = time.prefix { $0 != "+" && $0 != "Z" }.split(separator: ".")
        guard let first = parts.first else { return nil }
        let rest = parts.count > 1 ? String(parts[1].prefix(6)) : ""
        return Int(first.filter(\.isNumber).dropFirst(2) + rest + String(repeating: "0", count: 6 - rest.count))
    }

    private struct Head { var isThere: Bool, syncs: Bool, number: Int? }

    private func head() async throws(ServerProblem) -> Head {
        struct New: Decodable, Sendable { let syncs: Bool, number: Int }
        struct Old: Decodable, Sendable { let saved_at: String }
        do throws(ServerProblem) {
            var rows = try await AccountServer.shared.send(.syncLibrary, for: [New].self)
            if rows.isEmpty {
                // A new account. One that an iPhone saves to is switched over by the iPhone.
                try await AccountServer.shared.send(.startSyncing)
                rows = try await AccountServer.shared.send(.syncLibrary, for: [New].self)
            }
            if let row = rows.first, row.syncs { return Head(isThere: true, syncs: true, number: row.number) }
        } catch {
            guard case let .other(status, _) = error, status == 400 || status == 404 else { throw error }
        }
        let row = try await AccountServer.shared.send(.savedLibrary, for: [Old].self).first
        return Head(isThere: row != nil, syncs: false, number: row.flatMap { Self.stamp($0.saved_at) })
    }

    /// The names of all parts with their numbers.
    private func list(_ syncs: Bool) async throws(ServerProblem) -> [String: Int] {
        var all: [String: Int] = [:], count = 0
        while true {
            let call = ServerCall.partNames(from: count).selecting(syncs ? "name,number" : "name,saved_at")
            let rows = try await AccountServer.shared.send(call, for: [Row].self)
            for row in rows where Self.isUsed(row.name, syncs) { all[row.name] = row.version ?? 0 }
            count += rows.count
            if rows.count < ServerCall.rowsAtOnce { return all }
        }
    }

    private func fetch(_ names: [String], _ syncs: Bool, _ progress: (@Sendable (Double) -> Void)?) async throws(ServerProblem) -> [String: (data: Data, number: Int)] {
        var came: [String: (data: Data, number: Int)] = [:], done = 0
        // Lists and pictures many at once, long histories a few, as on the iPhone.
        for group in LibraryParts.groups(names, size: { LibraryKind.of($0) == .plays ? 100_000 : 30_000 }) {
            let rows = try await AccountServer.shared.send(.parts(group).selecting(syncs ? "name,data,number" : "name,data,saved_at"), for: [Row].self)
            for row in rows {
                if let number = row.version, let data = row.data.flatMap({ Packing.unpack(row.name, $0) }) { came[row.name] = (data, number) }
            }
            done += group.count
            progress?(Double(done) / Double(names.count))
        }
        return came
    }

    /// Someone signed in: name and photo first. True: nothing is saved in this account.
    func begin() async throws(ServerProblem) -> Bool {
        let head = try await head()
        index.syncs = head.syncs
        let server = try await list(head.syncs)
        let first = server.keys.filter { LibraryKind.of($0) == .profile }
        let came = try await fetch(first, head.syncs, nil)
        take(server.filter { came[$0.key] != nil }, came)
        post([])
        return server.isEmpty
    }

    private func take(_ server: [String: Int], _ came: [String: (data: Data, number: Int)]) {
        let before = Set(book.parts.keys)
        let changed = book.take(server, came)
        store(before.union(book.parts.keys).filter { came[$0] != nil || changed.contains($0) || server[$0] == nil })
        for name in changed { read(name) }
        sort()
        if !changed.isEmpty { post(changed) }
    }

    /// Fetches what is new on the server and saves what changed here, until both are the same. One at a time.
    func sync(_ progress: (@Sendable (Double) -> Void)? = nil) async throws(ServerProblem) {
        while let working { _ = await working.value }
        let task = Task { () -> Result<Void, ServerProblem> in
            defer { working = nil }
            do throws(ServerProblem) {
                try await meet(progress)
                return .success(())
            } catch {
                return .failure(error)
            }
        }
        working = task
        try await task.value.get()
    }

    /// Bytes sent in one go. All parts of one go are saved, or none.
    private static let most = 4_000_000

    private func meet(_ progress: (@Sendable (Double) -> Void)?) async throws(ServerProblem) {
        let round = round
        func isStill() -> Bool { round == self.round && !Task.isCancelled }
        for _ in 0..<8 {
            // First the library's number: what comes in meanwhile is seen the next time.
            let head = try await head()
            guard isStill() else { return }
            if head.syncs != index.syncs {
                // The parts' numbers mean something else now: all are fetched again.
                Log.write("library: \(head.syncs ? "it syncs now" : "it is only read")")
                index.syncs = head.syncs
                index.number = nil
                store([])
                post([])
            }
            if index.number == nil || index.number != head.number {
                let server = try await list(head.syncs)
                guard isStill() else { return }
                let wanted = book.wanted(server)
                let came = try await fetch(wanted, head.syncs, progress)
                guard isStill() else { return }
                take(server, came)
                // A part that didn't come is asked for the next time.
                index.number = came.count == wanted.count ? head.number : nil
                index.hasImported = head.syncs
                store([])
                Log.write("library: \(came.count) of \(wanted.count) parts came")
            }
            guard head.syncs else { return }
            if index.number != nil { copyIfDue() }
            guard book.hasChanges else { return }
            guard try await send(isStill) else { continue }
            if index.number != nil, !book.hasChanges { return }
        }
        throw .other(status: 0, "others save all the time")
    }

    /// False: something is newer there.
    private func send(_ isStill: () -> Bool) async throws(ServerProblem) -> Bool {
        let all = book.toSend
        let packed = all.map { (name: $0.name, data: $0.data.map { [name = $0.name] in Packing.pack(name, $0) }, on: $0.on) }
        // First what goes, so that there is room.
        let order = packed.indices.sorted { (packed[$0].data == nil ? 0 : 1, $0) < (packed[$1].data == nil ? 0 : 1, $1) }
        for group in LibraryParts.groups(order, size: { packed[$0].data?.count ?? 0 }, most: Self.most, count: 200) {
            let answer = try await AccountServer.shared.send(.sync(group.map { packed[$0] }, device: index.device), for: Int?.self)
            guard isStill() else { return true }
            guard let answer else {
                Log.write("library: something is newer on the server")
                index.number = nil
                return false
            }
            let sent = group.map { all[$0] }
            book.sent(sent, number: answer)
            // Someone else saved in between: that has to come first.
            index.number = index.number.map { $0 + 1 } == answer ? answer : nil
            store(sent.map(\.name))
            Log.write("library: \(sent.count) parts saved as \(answer)")
        }
        return true
    }
}
