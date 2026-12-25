import CryptoKit
import Foundation
import Observation
import UIKit

/// Saves the library to the account (0.54.0): by itself, shortly after a change, only the parts that changed,
/// on Wi-Fi and mobile data. And reads it back.
@MainActor
@Observable
final class LibraryKeeper {
    private struct File: Codable {
        /// The hash of each part on the server.
        var parts: [String: String] = [:]
        var savedAt: Date?
        /// Changed here and not saved yet.
        var pending: Set<LibraryKind> = []
        var isElsewhere = false
    }

    /// A part as it is here.
    private struct Part: Sendable {
        let name: String
        let contents: Data
        let hash: String

        init(_ name: String, _ contents: Data) {
            self.name = name
            self.contents = contents
            hash = SHA256.hash(data: contents).prefix(12).map { String(format: "%02x", $0) }.joined()
        }
    }

    private(set) var savedAt: Date?
    private(set) var problem: SavedLine.Stop?
    var line: SavedLine { .of(stop: problem, last: savedAt) }
    /// Everything is on the server.
    var isDone: Bool { pending.isEmpty && savedAt != nil }

    @ObservationIgnored private var parts: [String: String] = [:]
    @ObservationIgnored private var pending: Set<LibraryKind> = []
    /// How often each kind changed: more came while it was being saved.
    @ObservationIgnored private var changes: [LibraryKind: Int] = [:]
    @ObservationIgnored private var isRestoring = false
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var due: Date?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var moment = UIBackgroundTaskIdentifier.invalid
    @ObservationIgnored private var settingsWatch: (any NSObjectProtocol)?
    @ObservationIgnored private let file = SafeFile<File>(folder: .applicationSupportDirectory, name: "account-saved")

    @ObservationIgnored private let backup: Backup
    /// Not in a backup, only in the account.
    @ObservationIgnored private let recents: RecentSearches
    @ObservationIgnored private let metrics: Metrics

    init(backup: Backup, recents: RecentSearches, metrics: Metrics) {
        self.backup = backup
        self.recents = recents
        self.metrics = metrics
        load()
        // Settings are written in many places.
        settingsWatch = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.settingsMayHaveChanged() }
        }
    }

    var loadNote: String { file.note }

    private func load() {
        guard let saved = file.load() else { return }
        parts = saved.parts
        savedAt = saved.savedAt
        pending.formUnion(saved.pending)
        // Signed in before 0.55.0.
        if !parts.isEmpty, parts[LibraryKind.searches.rawValue] == nil { pending.insert(.searches) }
        if saved.isElsewhere { problem = .elsewhere }
    }

    private func store() {
        file.save(File(parts: parts, savedAt: savedAt, pending: pending, isElsewhere: problem == .elsewhere))
    }

    private func note(_ line: String) {
        metrics.recordQueueEvent("Saving: " + line)
    }

    private var isOn: Bool {
        guard !isRestoring, !file.isWaiting, Account.shared.person != nil else { return false }
        return Account.shared.cover == .none || Account.shared.cover == .newcomer
    }

    // MARK: Signing in and out

    /// Someone signed in: nothing of theirs was saved from here yet.
    func begin() {
        stop()
        pending = Set(LibraryKind.allCases)
        store()
    }

    func stop() {
        timer?.cancel()
        timer = nil
        due = nil
        saving?.cancel()
        parts = [:]
        pending = []
        savedAt = nil
        problem = nil
        failures = 0
        store()
    }

    // MARK: Changes

    func changed(_ kinds: LibraryKind...) {
        guard !isRestoring, Account.shared.person != nil else { return }
        for kind in kinds { changes[kind, default: 0] += 1 }
        if !pending.isSuperset(of: kinds) {
            pending.formUnion(kinds)
            store()
        }
        schedule(kinds.map(\.delay).min() ?? 0)
    }

    private func settingsMayHaveChanged() {
        // Many things in there aren't settings. Looked at only if nothing is about to be saved anyway.
        guard isOn, due == nil, !pending.contains(.settings), let part = Self.settingsPart(), parts[part.name] != part.hash else { return }
        changed(.settings)
    }

    func saveSoon() { schedule(1) }

    private func schedule(_ delay: TimeInterval) {
        guard problem != .elsewhere else { return }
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

    /// Vela came to the front.
    func appBecameActive() {
        if file.isWaiting { load() }
        guard isOn else { return }
        settingsMayHaveChanged()
        if !pending.isEmpty { schedule(3) }
    }

    /// Left: what waits is saved now, iOS gives a moment for it.
    func appMovedToBackground() {
        guard isOn, !pending.isEmpty, problem != .elsewhere else { return }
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

    // MARK: Saving

    /// Everything that waits, now. Returns when it is saved or can't be.
    func save() async {
        // What is on its way may be older than the last change.
        while let saving { await saving.value }
        guard isOn, problem != .elsewhere else { return }
        timer?.cancel()
        timer = nil
        due = nil
        let task = Task {
            await round()
            saving = nil
        }
        saving = task
        await task.value
    }

    private func round() async {
        guard await backup.isLoaded(), Profile.shared.isLoaded, recents.isLoaded else { return }
        let kinds = pending.union([.settings]), before = changes
        let here = await contents(of: kinds)
        guard !Task.isCancelled, let person = Account.shared.person else { return }
        let (send, remove) = LibraryParts.changes(here: here.mapValues(\.hash), saved: parts, kinds: kinds)
        let device = Account.shared.device
        do throws(ServerProblem) {
            var sent = 0
            if !(send.isEmpty && remove.isEmpty) || savedAt == nil {
                // First what goes, so that there is room.
                let packed = remove.map { (name: $0, data: String?.none) } + (await Self.packed(send.compactMap { here[$0] }))
                var groups = LibraryParts.groups(packed) { $0.data?.count ?? 0 }
                if groups.isEmpty { groups = [[]] }
                for group in groups {
                    try await AccountServer.shared.send(.save(group, device: device))
                    guard !Task.isCancelled, Account.shared.person?.id == person.id else { return }
                    for part in group {
                        parts[part.name] = part.data == nil ? nil : here[part.name]?.hash
                        sent += part.data?.count ?? 0
                    }
                    savedAt = Date()
                    store()
                }
            }
            pending = pending.filter { changes[$0] != before[$0] || !kinds.contains($0) }
            problem = nil
            failures = 0
            store()
            if sent > 0 || !remove.isEmpty { note("\(send.count) parts, \(sent / 1000) kB, \(remove.count) gone") }
            if !pending.isEmpty { schedule(pending.map(\.delay).min() ?? 0) }
        } catch {
            guard !Task.isCancelled else { return }
            failed(error)
        }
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
        case .otherDevice:
            problem = .elsewhere
            store()
        case .tooBig:
            // Tried again after the next change.
            problem = .tooBig
        case .signedOut:
            problem = .failed
            Account.shared.sessionEnded()
        default:
            problem = .failed
            failures += 1
            schedule(Double(SavedLine.pause(after: failures)))
        }
    }

    // MARK: One iPhone at a time

    /// Another iPhone may have signed in since.
    func checkDevice() async {
        struct Row: Decodable { let device: UUID }
        do throws(ServerProblem) {
            let rows = try await AccountServer.shared.send(.library, for: [Row].self)
            guard let row = rows.first, Account.shared.person != nil else { return }
            if row.device != Account.shared.device {
                problem = .elsewhere
                store()
            } else if problem == .elsewhere || problem == .offline {
                problem = nil
                schedule(0)
            }
        } catch {
            failed(error)
        }
    }

    /// "Use this iPhone instead": what the other one saved comes here first; then this one saves.
    func useHere() async {
        guard problem == .elsewhere else { return }
        problem = nil
        savedAt = nil
        do throws(ServerProblem) {
            try await AccountServer.shared.send(.useHere(device: Account.shared.device))
            await restore(try await fetch(try await names()))
            note("used here again")
            await save()
        } catch {
            if error == .offline || error == .signedOut {
                failed(error)
            } else {
                note("not used here: \(error)")
            }
            // Until it worked, the other one saves.
            problem = .elsewhere
            store()
        }
    }

    // MARK: The parts

    nonisolated private static func encoded(_ value: some Encodable) -> Data? {
        let encoder = JSONEncoder()
        // The same contents always give the same hash.
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(value)
    }

    private struct Collections: Codable, Sendable {
        var artists: [SavedArtist]
        var albums: [SavedAlbum]
        var playlists: [SavedPlaylist]
    }

    private static func settingsPart() -> Part? {
        encoded(BackupSettings.current()).map { Part(LibraryKind.settings.rawValue, $0) }
    }

    private func contents(of kinds: Set<LibraryKind>) async -> [String: Part] {
        let profile = kinds.contains(.profile) ? BackupProfile(name: Profile.shared.name) : nil
        let photo = kinds.contains(.profile) ? Profile.shared.photoURL : nil
        let settings = kinds.contains(.settings) ? Self.settingsPart() : nil
        let liked = kinds.contains(.liked) ? backup.likes.entries : nil
        let collections = !kinds.contains(.collections) ? nil
            : Collections(artists: backup.collections.artists, albums: backup.collections.albums, playlists: backup.collections.playlists)
        let playlists = kinds.contains(.playlists) ? backup.playlists.all : []
        let covers = kinds.contains(.playlists) ? backup.playlists.coverURLs : [:]
        let history = kinds.contains(.history) ? backup.history.entries : nil
        let plays = kinds.contains(.plays) ? await backup.history.log.text() : ""
        let searches = kinds.contains(.searches) ? recents.entries : nil
        let imported = kinds.contains(.imported) ? await backup.imported.contents() : nil
        return await Task.detached(priority: .utility) {
            var made: [Part] = []
            func add(_ name: String, _ value: (some Encodable)?) {
                if let data = value.flatMap({ Self.encoded($0) }) { made.append(Part(name, data)) }
            }
            add(LibraryKind.profile.rawValue, profile)
            if let data = photo.flatMap({ try? Data(contentsOf: $0) }) { made.append(Part(LibraryParts.photo, data)) }
            if let settings { made.append(settings) }
            add(LibraryKind.liked.rawValue, liked)
            add(LibraryKind.collections.rawValue, collections)
            for var playlist in playlists {
                // The name of a file on this iPhone.
                playlist.coverFile = nil
                add(LibraryParts.playlist(playlist.id), playlist)
                if let data = covers[playlist.id.uuidString].flatMap({ try? Data(contentsOf: $0) }) {
                    made.append(Part(LibraryParts.cover(playlist.id), data))
                }
            }
            add(LibraryKind.history.rawValue, history)
            add(LibraryKind.searches.rawValue, searches)
            for piece in LibraryParts.plays(plays) { made.append(Part(piece.name, Data(piece.text.utf8))) }
            for service in imported?.services ?? [] { add(LibraryParts.imported(service.rawValue), imported?[service]) }
            return Dictionary(made.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        }.value
    }

    nonisolated private static func isPicture(_ name: String) -> Bool {
        name == LibraryParts.photo || LibraryParts.coverID(name) != nil
    }

    /// Text gets much smaller; a JPEG wouldn't.
    private static func packed(_ parts: [Part]) async -> [(name: String, data: String?)] {
        await Task.detached(priority: .utility) {
            parts.map { part in
                let small = isPicture(part.name) ? part.contents : (try? (part.contents as NSData).compressed(using: .zlib) as Data)
                return (name: part.name, data: (small ?? part.contents).base64EncodedString())
            }
        }.value
    }

    nonisolated private static func unpacked(_ part: ServerPart) -> Data? {
        guard let data = Data(base64Encoded: part.data) else { return nil }
        if isPicture(part.name) { return data }
        return (try? (data as NSData).decompressed(using: .zlib) as Data) ?? data
    }

    // MARK: Reading

    /// The names of everything that is saved.
    func names() async throws(ServerProblem) -> [String] {
        var all: [String] = []
        while true {
            let rows = try await AccountServer.shared.send(.partNames(from: all.count), for: [ServerPartName].self)
            all += rows.map(\.name)
            if rows.count < ServerCall.rowsAtOnce { return all }
        }
    }

    func fetch(_ names: [String], progress: (@MainActor (Double) -> Void)? = nil) async throws(ServerProblem) -> [String: Data] {
        var all: [String: Data] = [:]
        // Lists and pictures many at once, long histories a few.
        let groups = LibraryParts.groups(names, size: { LibraryKind.of($0) == .imported ? 1_000_000 : LibraryKind.of($0) == .plays ? 100_000 : 30_000 })
        var done = 0
        for group in groups {
            let rows = try await AccountServer.shared.send(.parts(group), for: [ServerPart].self)
            let contents = await Task.detached(priority: .userInitiated) {
                rows.compactMap { row in Self.unpacked(row).map { (row.name, $0) } }
            }.value
            for (name, data) in contents { all[name] = data }
            done += group.count
            progress?(Double(done) / Double(names.count))
        }
        return all
    }

    /// The name and photo, for "Hi, name".
    func restoreProfile(_ contents: [String: Data]) {
        guard var profile = contents[LibraryKind.profile.rawValue].flatMap({ try? JSONDecoder().decode(BackupProfile.self, from: $0) }) else { return }
        profile.photo = contents[LibraryParts.photo]
        Profile.shared.addMissing(profile)
    }

    /// Adds what is missing here, as a backup does.
    func restore(_ contents: [String: Data]) async {
        let (file, unread, hashes) = await Task.detached(priority: .userInitiated) { Self.backupFile(contents) }.value
        let searches = contents[LibraryKind.searches.rawValue].flatMap { try? JSONDecoder().decode([RecentSearch].self, from: $0) }
        isRestoring = true
        _ = await backup.restore(file)
        if let searches { recents.addMissing(searches) }
        isRestoring = false
        if !unread.isEmpty { note("not readable: \(unread.joined(separator: ", "))") }
        parts = hashes
        // Compared once: what only this iPhone had is sent, the rest is there.
        pending = Set(LibraryKind.allCases)
        store()
    }

    nonisolated private static func backupFile(_ contents: [String: Data]) -> (BackupFile, unread: [String], hashes: [String: String]) {
        var file = BackupFile(playlists: [], covers: [:], liked: [], artists: [], albums: [], savedPlaylists: [], history: [],
                              playLog: "", settings: BackupSettings(values: [:]))
        var unread: [String] = []
        func read<Value: Decodable>(_ name: String, _ type: Value.Type) -> Value? {
            guard let data = contents[name] else { return nil }
            let value = try? JSONDecoder().decode(type, from: data)
            if value == nil { unread.append(name) }
            return value
        }
        file.profile = read(LibraryKind.profile.rawValue, BackupProfile.self)
        file.profile?.photo = contents[LibraryParts.photo]
        file.settings = read(LibraryKind.settings.rawValue, BackupSettings.self) ?? file.settings
        file.liked = read(LibraryKind.liked.rawValue, [LikedSongs.Entry].self) ?? []
        if let saved = read(LibraryKind.collections.rawValue, Collections.self) {
            file.artists = saved.artists
            file.albums = saved.albums
            file.savedPlaylists = saved.playlists
        }
        file.history = read(LibraryKind.history.rawValue, [PlayHistory.Entry].self) ?? []
        var plays = ImportedHistory()
        for name in contents.keys.sorted() {
            switch LibraryKind.of(name) {
            case .playlists:
                if let id = LibraryParts.coverID(name) {
                    file.covers[id.uuidString] = contents[name]
                } else if let playlist = read(name, Playlist.self) {
                    file.playlists.append(playlist)
                }
            case .plays:
                file.playLog += String(decoding: contents[name] ?? Data(), as: UTF8.self)
            case .imported:
                if let service = ImportService.allCases.first(where: { LibraryParts.imported($0.rawValue) == name }),
                   let new = read(name, ImportedPlays.self) {
                    plays.add(new, from: service)
                }
            default: break
            }
        }
        if !plays.isEmpty { file.imported = plays }
        // What can't be read here stays on the server.
        return (file, unread, contents.filter { !unread.contains($0.key) }.mapValues { Part("", $0).hash })
    }
}
