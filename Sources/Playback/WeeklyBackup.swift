import Foundation
import Observation

/// A backup by itself once a week, into a folder picked once (Settings > Storage, 0.44.0). It runs
/// when the app is opened and the last one is a week old.
@MainActor
@Observable
final class WeeklyBackup {
    static let shared = WeeklyBackup()

    enum Problem: String, Error {
        /// Moved away, deleted, or no longer allowed.
        case folder
        /// The folder is there; the file wasn't saved.
        case saving
    }

    /// Nil: off.
    private(set) var folderName: String?
    private(set) var problem: Problem?
    /// Debug report.
    @ObservationIgnored private(set) var note = "not run since the app started"
    var isOn: Bool { folderName != nil }

    /// iOS's permission for the folder; it stays valid after a restart.
    @ObservationIgnored private var bookmark: Data?
    @ObservationIgnored private var last: Date?
    @ObservationIgnored private var failedAt: Date?
    @ObservationIgnored private var task: Task<Void, Never>?

    private enum Key {
        static let folder = "backup.weekly.folder"
        static let name = "backup.weekly.folderName"
        static let last = "backup.weekly.last"
        static let problem = "backup.weekly.problem"
    }

    private init() {
        let defaults = UserDefaults.standard
        bookmark = defaults.data(forKey: Key.folder)
        folderName = defaults.string(forKey: Key.name)
        last = defaults.object(forKey: Key.last) as? Date
        problem = defaults.string(forKey: Key.problem).flatMap { Problem(rawValue: $0) }
    }

    private func store() {
        let defaults = UserDefaults.standard
        defaults.set(bookmark, forKey: Key.folder)
        defaults.set(folderName, forKey: Key.name)
        defaults.set(last, forKey: Key.last)
        defaults.set(problem?.rawValue, forKey: Key.problem)
    }

    /// The folder was picked: the first backup is made at once.
    func use(_ folder: URL, for backup: Backup) {
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        bookmark = try? folder.bookmarkData()
        folderName = Self.name(of: folder)
        last = nil
        failedAt = nil
        problem = bookmark == nil ? .folder : nil
        store()
        runIfDue(backup)
    }

    /// The files stay where they are.
    func turnOff() {
        bookmark = nil
        folderName = nil
        last = nil
        failedAt = nil
        problem = nil
        store()
    }

    /// One at a time; the time is checked when it is its turn.
    func runIfDue(_ backup: Backup) {
        guard isOn else { return }
        let before = task
        task = Task {
            await before?.value
            await run(backup)
        }
    }

    private func run(_ backup: Backup) async {
        let now = Date()
        // Never a backup of lists that aren't loaded: it would push out a good one.
        guard let bookmark, WeeklyBackupRules.isDue(last: last, failedAt: failedAt, now: now),
              await backup.isLoaded(), await !backup.isEmpty() else { return }
        let result: Result<Saved, Problem>
        do {
            let data = try await backup.make()
            let name = WeeklyBackupRules.fileName(day: BackupStrings.isoDay(now))
            result = await Task.detached(priority: .utility) { Self.save(data, as: name, in: bookmark) }.value
        } catch {
            result = .failure(.saving)
        }
        // Turned off, or another folder, in the meantime.
        guard self.bookmark == bookmark else { return }
        switch result {
        case let .success(saved):
            if let fresh = saved.bookmark { self.bookmark = fresh }
            folderName = saved.folderName
            last = now
            failedAt = nil
            problem = nil
            UserDefaults.standard.set(now.timeIntervalSince1970, forKey: Backup.lastExportKey)
            note = "saved, \(saved.removed) old removed"
        case let .failure(reason):
            failedAt = now
            problem = reason
            note = "failed (\(reason.rawValue))"
        }
        store()
    }

    // MARK: Files

    private struct Saved: Sendable {
        let folderName: String
        /// Instead of one that got old.
        let bookmark: Data?
        let removed: Int
    }

    nonisolated private static func save(_ data: Data, as name: String, in bookmark: Data) -> Result<Saved, Problem> {
        var isStale = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale) else { return .failure(.folder) }
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        let path = folder.path(percentEncoded: false)
        guard !WeeklyBackupRules.isDeleted(path: path), (try? folder.checkResourceIsReachable()) == true else {
            return .failure(.folder)
        }

        let file = folder.appending(path: name, directoryHint: .notDirectory)
        do {
            try coordinate(file, .forReplacing) { try data.write(to: $0, options: .atomic) }
        } catch let error as CocoaError where [.fileWriteNoPermission, .fileNoSuchFile, .fileReadNoPermission].contains(error.code) {
            return .failure(.folder)
        } catch {
            return .failure(.saving)
        }
        // Older ones go only when the new one is really there.
        guard (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize == data.count else { return .failure(.saving) }
        let old = WeeklyBackupRules.toRemove((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [])
        for name in old {
            try? coordinate(folder.appending(path: name, directoryHint: .notDirectory), .forDeleting) {
                try FileManager.default.removeItem(at: $0)
            }
        }
        var fresh: Data?
        if isStale { fresh = try? folder.bookmarkData() }
        return .success(Saved(folderName: Self.name(of: folder), bookmark: fresh, removed: old.count))
    }

    /// iCloud Drive asks that others wait while a file changes.
    nonisolated private static func coordinate(_ url: URL, _ options: NSFileCoordinator.WritingOptions,
                                               _ work: (URL) throws -> Void) throws {
        var coordinationError: NSError?
        var result: Result<Void, any Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &coordinationError) { target in
            result = Result { try work(target) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        try result.get()
    }

    /// As Files shows it ("iCloud Drive", not "com~apple~CloudDocs").
    nonisolated private static func name(of folder: URL) -> String {
        (try? folder.resourceValues(forKeys: [.localizedNameKey]))?.localizedName ?? folder.lastPathComponent
    }
}
