import Foundation
import Observation

/// What was played on other services, in a file of its own beside Vela's log (0.49.0). Read when it is first
/// needed, not at launch: it can have 100,000 plays.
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

    /// False while the file can't be opened (`SafeFile`).
    var isLoaded: Bool {
        read()
        return !file.isWaiting
    }

    /// For the backup; nil: nothing was imported.
    var contents: ImportedHistory? {
        read()
        return history.isEmpty ? nil : history
    }

    /// The same for autoplay, which asks while a song starts: a file that isn't read yet is read off the main thread.
    func contentsLater() async -> ImportedHistory? {
        guard !isRead else { return contents }
        return await Task.detached(priority: .utility) {
            let file = URL.applicationSupportDirectory.appending(path: "imported-history.json")
            return (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(ImportedHistory.self, from: $0) }
        }.value
    }

    func read() {
        guard !isRead || file.isWaiting else { return }
        isRead = true
        history.addMissing(file.load() ?? ImportedHistory())
        update()
    }

    /// Returns how many plays were new. Comparing 100,000 plays takes a moment, so it isn't done on the main thread.
    @discardableResult
    func add(_ plays: ImportedPlays, from service: ImportService) async -> Int {
        read()
        let before = history
        let (all, added) = await Task.detached(priority: .userInitiated) {
            var all = before
            let added = all.add(plays, from: service)
            return (all, added)
        }.value
        // Something else was added or removed in the meantime.
        guard history == before else { return await add(plays, from: service) }
        if added > 0 {
            history = all
            save()
        }
        return added
    }

    func remove(_ service: ImportService) {
        read()
        history.remove(service)
        save()
    }

    /// Backup import. Returns how many plays were new.
    func addMissing(_ other: ImportedHistory) async -> Int {
        var count = 0
        for service in other.services {
            if let plays = other[service] { count += await add(plays, from: service) }
        }
        return count
    }

    private func save() {
        file.save(history)
        update()
    }

    private func update() {
        lines = history.services.compactMap { service in
            history[service].map { Line(service: service, plays: $0.counted, span: $0.span) }
        }
    }
}
