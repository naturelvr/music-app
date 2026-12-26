import Foundation
import Observation
import UIKit

/// Keeps the library here and in the account the same (0.54.0; both ways since 0.58.0, `LINUX.md`, syncing). What changed
/// here is saved by itself, shortly after, only the parts that changed; what another device saved comes here. On Wi-Fi and
/// mobile data. How two devices' changes are put together: `SyncMerge`.
@MainActor
@Observable
final class LibraryKeeper {
    /// What versions before 0.58.0 kept: the hash of each part on the server.
    private struct OldFile: Codable {
        var parts: [String: String]
    }

    /// When everything here and in the account was the same last.
    private(set) var savedAt: Date?
    private(set) var problem: SavedLine.Stop?
    var line: SavedLine { .of(stop: problem, last: savedAt) }
    /// Everything is on the server.
    var isDone: Bool { pending.isEmpty && !desk.book.hasChanges && savedAt != nil }

    /// Changed only by the round that is running, and by `stop`.
    @ObservationIgnored private var desk = SyncDesk()
    @ObservationIgnored private let files = SyncFiles()
    /// Lists that weren't looked at since they changed. All of them at first: Vela may have been closed before it could.
    @ObservationIgnored private var pending = Set(LibraryKind.allCases)
    /// How often each list changed here.
    @ObservationIgnored private var changes: [LibraryKind: Int] = [:]
    /// What comes from another device goes into the lists: no change made here.
    @ObservationIgnored private var isTaking = false
    @ObservationIgnored private var isReady = false
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var loadLine = "not loaded"
    /// Counts sign-outs: what was asked before one doesn't come in after it.
    @ObservationIgnored private var person = 0
    /// Whose library this is. It stays when the server ended the session, until someone signs in.
    @ObservationIgnored private var owner: String?
    /// From a version that didn't sync, until the first round is through.
    @ObservationIgnored private var oldHashes: [String: String] = [:]

    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var due: Date?
    @ObservationIgnored private var working: Task<Result<Void, ServerProblem>, Never>?
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var moment = UIBackgroundTaskIdentifier.invalid
    @ObservationIgnored private var settingsWatch: (any NSObjectProtocol)?
    @ObservationIgnored private var isInFront = false
    @ObservationIgnored private lazy var live = LiveLine(tell: { [weak self] in self?.hear($0) }, note: { [weak self] in self?.note($0) })
    /// The queue on the other devices goes over the same line (0.59.0).
    @ObservationIgnored private let devices: Devices
    @ObservationIgnored private var closing: Task<Void, Never>?
    @ObservationIgnored private var closingMoment = UIBackgroundTaskIdentifier.invalid

    @ObservationIgnored private let lists: LibraryLists
    @ObservationIgnored private let metrics: Metrics

    init(backup: Backup, recents: RecentSearches, devices: Devices, metrics: Metrics) {
        lists = LibraryLists(backup: backup, recents: recents)
        self.devices = devices
        self.metrics = metrics
        devices.speak = { [weak self] in self?.live.say($0) }
        devices.isLineOpen = { [weak self] in self?.live.isOpen == true }
        devices.wakeLine = { [weak self] in self?.live.wake() }
        devices.onNeed = { [weak self] in self?.listen() }
        load()
        // Settings are written in many places.
        settingsWatch = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.settingsMayHaveChanged() }
        }
    }

    var loadNote: String { loadLine }

    private func note(_ line: String) {
        metrics.recordQueueEvent("Syncing: " + line)
    }

    private var isOn: Bool {
        guard isReady, Account.shared.person != nil else { return false }
        return Account.shared.cover == .none || Account.shared.cover == .newcomer
    }

    // MARK: The files

    private func load() {
        guard !isReady, loading == nil else { return }
        let person = person
        loading = Task {
            let read = await files.load()
            guard person == self.person else { return }
            loading = nil
            switch read {
            case .locked:
                loadLine = "can't be read yet"
                return
            case .missing:
                loadLine = "no file yet"
                let old = SafeFile<OldFile>(folder: .applicationSupportDirectory, name: Self.oldName)
                oldHashes = old.load()?.parts ?? [:]
                if old.isWaiting {
                    loadLine = "the old file can't be read yet"
                    return
                }
            case let .kept(kept):
                loadLine = "loaded, \(kept.desk.book.parts.count) parts"
                desk = kept.desk
                savedAt = kept.savedAt
                owner = kept.owner
            }
            isReady = true
            takeBack()
            if isInFront { appBecameActive() }
        }
    }

    private static let oldName = "account-saved"

    private static func removeOldFile() {
        for end in [".json", ".copy.json"] {
            try? FileManager.default.removeItem(at: .applicationSupportDirectory.appending(path: oldName + end))
        }
    }

    /// First the lists, then what is known of them: else something that came would look deleted here after a crash.
    private func store() async {
        await lists.written()
        let person = person
        owner = Account.shared.person?.id ?? owner
        guard let problem = await files.save(desk, savedAt: savedAt, owner: owner), person == self.person else { return }
        note("not kept: \(problem)")
    }

    /// A list's file is lost, but what it had is known: it comes back, and nobody takes it for deleted.
    private func takeBack() {
        let lost = lists.new
        let names = desk.book.names.filter { name in desk.here[name] != nil && LibraryKind.of(name).map(lost.contains) == true }
        guard !names.isEmpty else { return }
        note("lost here, comes back: \(names.count) parts")
        put(LibraryNews(names, in: desk.book))
    }

    // MARK: Signing in and out

    /// Someone signs in. The account syncs from now on. Returns the names of everything that is in it.
    func open() async throws(ServerProblem) -> [String] {
        _ = try await head()
        return try await list().keys.sorted()
    }

    /// Someone else's library is on this iPhone: the server ended their session, they didn't sign out.
    func isOfAnother(_ id: String) async -> Bool {
        load()
        await loading?.value
        return owner != nil && owner != id
    }

    /// Someone signed in. Nothing is known of their library yet, except after a session that the server ended.
    func begin(_ id: String) {
        guard isReady, owner == id else { return stop() }
        pause()
    }

    /// Nothing that was asked until now comes in any more.
    @discardableResult
    private func pause() -> Task<Result<Void, ServerProblem>, Never>? {
        person += 1
        close()
        timer?.cancel()
        timer = nil
        due = nil
        working?.cancel()
        pending = Set(LibraryKind.allCases)
        problem = nil
        failures = 0
        return working
    }

    func stop() {
        let last = pause(), person = person
        desk = SyncDesk()
        oldHashes = [:]
        savedAt = nil
        owner = nil
        // Nothing of the last person's is read any more.
        isReady = false
        loading = Task {
            _ = await last?.value
            await files.clear()
            Self.removeOldFile()
            guard person == self.person else { return }
            loading = nil
            isReady = true
        }
    }

    // MARK: Changes

    func changed(_ kinds: LibraryKind...) {
        guard !isTaking, Account.shared.person != nil else { return }
        for kind in kinds { changes[kind, default: 0] += 1 }
        pending.formUnion(kinds)
        schedule(kinds.map(\.delay).min() ?? 0)
    }

    private func settingsMayHaveChanged() {
        // Many things in there aren't settings. Looked at only if they aren't going to be anyway.
        guard !isTaking, isOn, !pending.contains(.settings), let now = LibraryLists.settingsHash(),
              desk.here[LibraryKind.settings.rawValue] != now else { return }
        changed(.settings)
    }

    func saveSoon() { schedule(1) }

    private func schedule(_ delay: TimeInterval) {
        let new = Date().addingTimeInterval(delay)
        if let due, due <= new { return }
        due = new
        timer?.cancel()
        timer = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            due = nil
            timer = nil
            await save()
        }
    }

    /// Vela came to the front: what others saved meanwhile comes, and from now on at once.
    func appBecameActive() {
        isInFront = true
        load()
        guard isOn else { return }
        settingsMayHaveChanged()
        schedule(0.5)
        // It may have slept.
        live.wake()
        listen()
    }

    // MARK: The live line

    private func hear(_ event: LiveLine.Event) {
        if case .news = event { return schedule(0.2) }
        devices.hear(event)
    }

    /// While Vela is open, and in the background while music plays here: the other devices show it (0.59.0).
    private func listen() {
        guard isOn, let person = Account.shared.person else { return }
        guard isInFront || devices.needsLine else { return closeSoon() }
        closing?.cancel()
        endClosing()
        devices.begin(as: Account.shared.device)
        guard !live.isRunning else { return }
        live.start(person: person.id, device: Account.shared.device)
        devices.lineStarts()
    }

    private static let staysFor = 20.0

    /// Paused in the background: for a moment another device can still press play here, then iOS lets Vela sleep.
    private func closeSoon() {
        guard live.isRunning, closing == nil else { return }
        closingMoment = UIApplication.shared.beginBackgroundTask(withName: "Devices") { [weak self] in self?.close() }
        closing = Task {
            // At once: iOS may give less time.
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { await devices.save() }
            try? await Task.sleep(for: .seconds(Self.staysFor))
            guard !Task.isCancelled else { return }
            await devices.save()
            if !Task.isCancelled { close() }
        }
    }

    private func close() {
        if live.isRunning {
            live.stop()
            devices.lineStops()
        }
        closing?.cancel()
        endClosing()
    }

    private func endClosing() {
        closing = nil
        guard closingMoment != .invalid else { return }
        UIApplication.shared.endBackgroundTask(closingMoment)
        closingMoment = .invalid
    }

    /// Left: what waits is saved now, iOS gives a moment for it.
    func appMovedToBackground() {
        isInFront = false
        listen()
        guard isOn, !pending.isEmpty || desk.book.hasChanges else { return }
        guard moment == .invalid else { return }
        moment = UIApplication.shared.beginBackgroundTask(withName: "Saving") { [weak self] in self?.endMoment() }
        Task {
            await save()
            endMoment()
        }
    }

    private func endMoment() {
        guard moment != .invalid else { return }
        UIApplication.shared.endBackgroundTask(moment)
        moment = .invalid
    }

    // MARK: One round

    /// Makes both the same, now. Returns when they are, or can't be.
    func save() async {
        await loading?.value
        // What is on its way may be older than the last change.
        while let working { _ = await working.value }
        guard isOn else { return }
        timer?.cancel()
        timer = nil
        due = nil
        let person = person
        _ = await work {
            let result = await self.meet()
            guard person == self.person else { return result }
            switch result {
            case .success:
                self.problem = nil
                self.failures = 0
                self.savedAt = Date()
                await self.store()
                guard person == self.person else { return result }
                if let problem = await self.files.keepToday() { self.note("no copy: \(problem)") }
                guard person == self.person else { return result }
                if !self.pending.isEmpty { self.schedule(self.pending.map(\.delay).min() ?? 0) }
                self.listen()
            case let .failure(problem):
                if !Task.isCancelled { self.failed(problem) }
            }
            return result
        }
    }

    /// "Hi, name": the whole library comes, and is put together with what is here. It is saved after that.
    func fetchAll(_ progress: @escaping @MainActor (Double) -> Void) async throws(ServerProblem) {
        await loading?.value
        while let working { _ = await working.value }
        try await work { await self.meet(isSending: false, progress) }.get()
    }

    /// One at a time.
    private func work(_ action: @escaping @MainActor () async -> Result<Void, ServerProblem>) async -> Result<Void, ServerProblem> {
        let task = Task {
            let result = await action()
            working = nil
            return result
        }
        working = task
        return await task.value
    }

    private func meet(isSending: Bool = true, _ progress: (@MainActor (Double) -> Void)? = nil) async -> Result<Void, ServerProblem> {
        do throws(ServerProblem) {
            try await meet(isSending, progress)
            return .success(())
        } catch {
            return .failure(error)
        }
    }

    /// Fetches what is new on the server and saves what changed here, until both are the same.
    private func meet(_ isSending: Bool, _ progress: (@MainActor (Double) -> Void)?) async throws(ServerProblem) {
        let person = person
        func isStill() -> Bool { person == self.person && !Task.isCancelled }
        guard await lists.isLoaded() else { throw .other(status: 0, "a list can't be opened yet") }
        for _ in 0..<8 {
            // Also without a connection: when something was changed counts.
            await look()
            guard isStill() else { return }
            // First the library's number: what comes in meanwhile is seen the next time.
            let head = try await head()
            guard isStill() else { return }
            if desk.number == nil || desk.number != head {
                let server = try await list()
                let wanted = desk.book.wanted(server)
                let came = try await fetch(wanted, progress)
                guard isStill() else { return }
                await keepFirst(came)
                await take(server, came)
                guard isStill() else { return }
                // A part that didn't come is asked for the next time.
                desk.number = came.count == wanted.count ? head : nil
                await store()
                guard isStill() else { return }
                if !oldHashes.isEmpty, desk.number != nil {
                    oldHashes = [:]
                    Self.removeOldFile()
                }
                if !wanted.isEmpty { note("\(came.count) of \(wanted.count) parts came") }
                // The plays, now that those of others are known.
                await look()
                guard isStill() else { return }
            }
            guard isSending else { return }
            guard desk.book.hasChanges else {
                if desk.number == nil { continue }
                return
            }
            guard try await send(isStill) else { continue }
            guard isStill() else { return }
            if desk.number != nil, !desk.book.hasChanges { return }
        }
        throw .other(status: 0, "others save all the time")
    }

    // MARK: Here

    /// Lists to look at. The plays only when everybody else's are known: what is in none of theirs is this iPhone's.
    private var toLookAt: Set<LibraryKind> { desk.number == nil ? pending.subtracting([.plays]) : pending }

    /// What was changed in the lists goes into the book, with the time.
    private func look() async {
        let kinds = toLookAt.union([.settings]), before = changes, person = person
        let found = await lists.look(kinds, desk.book, device: Account.shared.device)
        let old = desk
        let (new, isChanged) = await Task.detached(priority: .utility) {
            var desk = old
            let isChanged = desk.look(found.parts) { name in !found.closed.contains(name) && LibraryKind.of(name).map(kinds.contains) == true }
            return (desk, isChanged)
        }.value
        guard person == self.person, !Task.isCancelled else { return }
        desk = new
        pending = pending.filter { changes[$0] != before[$0] || !kinds.contains($0) }
        if !found.lostPlays.isEmpty {
            note("\(found.lostPlays.count) lines of the play log were lost, they come back")
            await lists.backup.history.log.addMissing(found.lostPlays.joined(separator: "\n") + "\n")
        }
        if isChanged { await store() }
    }

    /// Before the first time anything is put together: what was here, and what was in the account.
    private func keepFirst(_ came: [String: (data: Data, number: Int)]) async {
        guard desk.number == nil, savedAt == nil else { return }
        let book = desk.book
        var here = Dictionary(uniqueKeysWithValues: book.names.compactMap { name in book[name].map { (name, $0) } })
        here["plays:all"] = Data(await lists.backup.history.log.text().utf8)
        for (name, contents) in [("first-iphone", here), ("first-account", came.mapValues(\.data))] {
            if let problem = await files.keepFirst(name, contents) { note("no copy \(name): \(problem)") }
        }
    }

    /// What came is put together with what is here, and goes into the lists.
    private func take(_ server: [String: Int], _ came: [String: (data: Data, number: Int)]) async {
        let person = person
        while true {
            // Something was changed here since it was looked at: that first, else it would be lost.
            settingsMayHaveChanged()
            if !toLookAt.isEmpty { await look() }
            guard person == self.person, !Task.isCancelled else { return }
            let old = desk, before = changes, saved = oldHashes
            let (new, news) = await Task.detached(priority: .userInitiated) {
                var desk = old
                if !saved.isEmpty { desk.adopt(came, saved: saved, hash: LibraryParcel.hash) }
                let names = desk.take(server, came)
                return (desk, LibraryNews(names, in: desk.book))
            }.value
            guard person == self.person, !Task.isCancelled else { return }
            settingsMayHaveChanged()
            if changes != before || !toLookAt.isEmpty { continue }
            desk = new
            put(news)
            await lists.takeLong(news)
            return
        }
    }

    /// Into the lists, without a pause: nothing can be changed in between.
    private func put(_ news: LibraryNews) {
        isTaking = true
        for (name, hash) in lists.take(news) { desk.took(name, hash) }
        isTaking = false
        if !news.unread.isEmpty { note("not readable: \(news.unread.joined(separator: ", "))") }
    }

    // MARK: The server

    /// The library's number. An account that didn't sync until now does from here on.
    private func head() async throws(ServerProblem) -> Int {
        func ask() async throws(ServerProblem) -> ServerLibrary? {
            try await AccountServer.shared.send(.syncLibrary, for: [ServerLibrary].self).first
        }
        if let library = try await ask(), library.syncs { return library.number }
        try await AccountServer.shared.send(.startSyncing)
        note("the account syncs from now on")
        guard let library = try await ask(), library.syncs else { throw .other(status: 200, "it doesn't sync") }
        return library.number
    }

    /// The names of everything that is saved, each with its number.
    private func list() async throws(ServerProblem) -> [String: Int] {
        var all: [String: Int] = [:], count = 0
        while true {
            let rows = try await AccountServer.shared.send(.partNames(from: count), for: [ServerPartName].self)
            // From a newer Vela: left alone.
            for row in rows where LibraryKind.of(row.name) != nil { all[row.name] = row.number }
            count += rows.count
            if rows.count < ServerCall.rowsAtOnce { return all }
        }
    }

    private func fetch(_ names: [String], _ progress: (@MainActor (Double) -> Void)?) async throws(ServerProblem) -> [String: (data: Data, number: Int)] {
        var all: [String: (data: Data, number: Int)] = [:]
        // Lists and pictures many at once, long histories a few.
        let groups = LibraryParts.groups(names, size: { LibraryKind.of($0) == .imported ? 1_000_000 : LibraryKind.of($0) == .plays ? 100_000 : 30_000 })
        var done = 0
        for group in groups {
            let rows = try await AccountServer.shared.send(.parts(group), for: [ServerPart].self)
            let contents = await Task.detached(priority: .userInitiated) {
                rows.compactMap { row in LibraryParcel.unpack(row).map { (row.name, $0, row.number) } }
            }.value
            for (name, data, number) in contents { all[name] = (data, number) }
            done += group.count
            progress?(Double(done) / Double(names.count))
        }
        return all
    }

    /// The name and photo, for "Hi, name".
    func fetchProfile(_ names: [String]) async throws(ServerProblem) {
        let came = try await fetch(names.filter { LibraryKind.of($0) == .profile }, nil)
        guard var profile = came[LibraryKind.profile.rawValue].flatMap({ try? JSONDecoder().decode(BackupProfile.self, from: $0.data) }) else { return }
        profile.photo = came[LibraryParts.photo]?.data
        Profile.shared.addMissing(profile)
    }

    /// Bytes sent in one go. All parts of one go are saved, or none.
    private static let most = 4_000_000

    /// False: something is newer there.
    private func send(_ isStill: () -> Bool) async throws(ServerProblem) -> Bool {
        let all = desk.book.toSend
        let packed = await Task.detached(priority: .utility) {
            all.map { part in (name: part.name, data: part.data.map { LibraryParcel.pack(part.name, $0) }, on: part.on) }
        }.value
        // First what goes, so that there is room.
        let order = packed.indices.filter { packed[$0].data == nil } + packed.indices.filter { packed[$0].data != nil }
        for group in LibraryParts.groups(order, size: { packed[$0].data?.count ?? 0 }, most: Self.most, count: 200) {
            guard isStill() else { return true }
            let answer = try await AccountServer.shared.send(.sync(group.map { packed[$0] }, device: Account.shared.device), for: Int?.self)
            guard isStill() else { return true }
            guard let answer else {
                note("something is newer in the account")
                desk.number = nil
                return false
            }
            desk.sent(group.map { all[$0] }, number: answer)
            await store()
            guard isStill() else { return true }
            note("\(group.count) parts, \(group.reduce(0) { $0 + (packed[$1].data?.count ?? 0) } / 1000) kB saved")
        }
        return true
    }

    /// Also when the Account page couldn't ask.
    func failed(_ error: ServerProblem) {
        note("failed: \(error)")
        switch error {
        case .offline:
            problem = .offline
            LoadAgain.shared.whenOnline("account") { [self] in
                if problem == .offline { problem = nil }
                schedule(0)
            }
        case .tooBig:
            // Tried again after the next change.
            problem = .tooBig
        case .signedOut:
            problem = .failed
            close()
            Account.shared.sessionEnded()
        default:
            problem = .failed
            failures += 1
            schedule(Double(SavedLine.pause(after: failures)))
        }
    }
}
