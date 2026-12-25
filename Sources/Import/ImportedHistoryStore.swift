import Foundation
import Observation

/// What was played on other services, in a file of its own beside Vela's log (0.49.0). Read when it is first
/// needed, not at launch, and never on the main thread (0.52.0): it can have 100,000 plays.
@MainActor
@Observable
final class ImportedHistoryStore {
    /// One row on Import music.
    struct Line: Equatable, Identifiable {
        let service: ImportService
        let plays: Int
        let span: ClosedRange<Date>?
        var id: ImportService { service }
    }

    private(set) var lines: [Line] = []
    @ObservationIgnored private var history = ImportedHistory()
    @ObservationIgnored private let file = SafeFile<ImportedHistory>(folder: .applicationSupportDirectory, name: "imported-history")
    @ObservationIgnored private var isRead = false
    @ObservationIgnored private var reading: Task<Void, Never>?
    /// After every change: it is saved to the account (0.54.0).
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    /// False while the file can't be opened (`SafeFile`).
    func isLoaded() async -> Bool {
        await read()
        return !file.isWaiting
    }

    /// Nil: nothing was imported.
    func contents() async -> ImportedHistory? {
        await read()
        return history.isEmpty ? nil : history
    }

    func read() async {
        if let reading { return await reading.value }
        guard !isRead || file.isWaiting else { return }
        let task = Task {
            let saved = await file.loadLater() ?? ImportedHistory()
            isRead = true
            reading = nil
            if history.isEmpty {
                await take(saved)
            } else {
                // Added while the file couldn't be opened: kept, too.
                var all = history
                all.addMissing(saved)
                await take(all, isNew: true)
            }
        }
        reading = task
        await task.value
    }

    /// Returns how many plays were new. Comparing 100,000 plays takes a moment, so it isn't done on the main thread.
    @discardableResult
    func add(_ plays: ImportedPlays, from service: ImportService) async -> Int {
        await read()
        let before = history
        let (all, added) = await Task.detached(priority: .userInitiated) {
            var all = before
            let added = all.add(plays, from: service)
            return (all, added)
        }.value
        // Something else was added or removed in the meantime.
        guard history == before else { return await add(plays, from: service) }
        if added > 0 {
            await take(all, isNew: true)
        }
        return added
    }

    func remove(_ service: ImportService) async {
        await read()
        var rest = history
        rest.remove(service)
        await take(rest, isNew: true)
    }

    func written() async { await file.written() }

    /// From another device (0.58.0). Nil: it was removed there.
    func replace(_ service: ImportService, with plays: ImportedPlays?) async {
        await read()
        var all = history
        if let plays { all.set(plays, for: service) } else { all.remove(service) }
        await take(all, isNew: true)
    }

    /// Signed out (0.54.0).
    func removeAll() async {
        await read()
        await take(ImportedHistory(), isNew: true)
    }

    /// Backup import. Returns how many plays were new.
    func addMissing(_ other: ImportedHistory) async -> Int {
        var count = 0
        for service in other.services {
            if let plays = other[service] { count += await add(plays, from: service) }
        }
        return count
    }

    /// `isNew`: not from the file as it is.
    private func take(_ all: ImportedHistory, isNew: Bool = false) async {
        history = all
        if isNew {
            file.save(all)
            onChange?()
        }
        let made = await Task.detached(priority: .userInitiated) {
            all.services.compactMap { service in
                all[service].map { Line(service: service, plays: $0.counted, span: $0.span) }
            }
        }.value
        // Something else was added or removed in the meantime.
        if history == all { lines = made }
    }
}
