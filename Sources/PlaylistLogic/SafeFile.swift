import Foundation

/// A JSON file with a second copy (0.42.0): Liked songs, play history, playlists, Library, recent
/// searches. Changes are written in the order made, whole files only, each time to the file and then
/// to its copy.
/// - Damaged or gone: the copy is used and written back; a damaged file is kept aside.
/// - There, but it can't be read, and neither can the copy (the phone wasn't unlocked yet): nothing is
///   written, so the list on the phone isn't replaced by an empty one. Load again later.
@MainActor
final class SafeFile<Value: Codable & Sendable> {
    /// What happened at load, for the debug report.
    private(set) var note = "not loaded"
    /// It can't be read yet; `save` does nothing until a `load` succeeds.
    private(set) var isWaiting = false
    /// Nothing was saved yet, or it is lost.
    private(set) var isNew = false

    private let url: URL
    private let copyURL: URL
    private let queue: DispatchQueue

    /// `name` without ".json".
    init(folder: URL, name: String) {
        url = folder.appendingPathComponent(name + ".json")
        copyURL = folder.appendingPathComponent(name + ".copy.json")
        queue = DispatchQueue(label: name + ".write", qos: .utility)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// The saved value; nil: nothing saved yet, or nothing that can be read (`note`).
    func load() -> Value? {
        let main = Self.read(url)
        return take(main, main.isValue ? .missing : Self.read(copyURL))
    }

    /// The same, read off the main thread: for a long file.
    func loadLater() async -> Value? {
        let first = url, second = copyURL
        let (main, copy) = await Task.detached(priority: .userInitiated) {
            let main = Self.read(first)
            return (main, main.isValue ? Read.missing : Self.read(second))
        }.value
        return take(main, copy)
    }

    private func take(_ main: Read, _ copy: Read) -> Value? {
        isWaiting = false
        isNew = false
        if case let .value(value, data) = main {
            note = "loaded"
            // The first start with copies, or a copy that is damaged or behind.
            let target = copyURL
            queue.async {
                if (try? Data(contentsOf: target)) != data { try? data.write(to: target, options: .atomic) }
            }
            return value
        }

        if case let .value(value, data) = copy {
            note = "\(main.words)\(setAside(main, url)); second copy used"
            let target = url
            queue.async { try? data.write(to: target, options: .atomic) }
            return value
        }
        if main.isLocked || copy.isLocked {
            isWaiting = true
            note = "can't be read yet: \(main.words); second copy: \(copy.words)"
            return nil
        }
        isNew = true
        if case .missing = main, case .missing = copy {
            note = "no file yet"
            return nil
        }
        note = "\(main.words)\(setAside(main, url)); second copy: \(copy.words)\(setAside(copy, copyURL))"
        return nil
    }

    func save(_ value: Value) {
        guard !isWaiting else { return }
        let targets = [url, copyURL]
        queue.async {
            guard let data = try? JSONEncoder().encode(value) else { return }
            for target in targets { try? data.write(to: target, options: .atomic) }
        }
    }

    /// Everything asked for so far is written.
    func written() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async { continuation.resume() }
        }
    }

    /// Waits until everything asked for so far is written (tests).
    func finishWriting() {
        queue.sync {}
    }

    // MARK: Reading

    private enum Read: Sendable {
        case value(Value, Data)
        case missing
        case damaged(String)
        /// It is there, but can't be opened.
        case locked(String)

        var isValue: Bool {
            if case .value = self { true } else { false }
        }

        var isLocked: Bool {
            if case .locked = self { true } else { false }
        }

        var words: String {
            switch self {
            case .value: "loaded"
            case .missing: "no file"
            case let .damaged(reason): "unreadable: \(reason)"
            case let .locked(reason): "can't be opened: \(reason)"
            }
        }
    }

    nonisolated private static func read(_ url: URL) -> Read {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            return FileManager.default.fileExists(atPath: url.path) ? .locked(error.localizedDescription) : .missing
        }
        do {
            return .value(try JSONDecoder().decode(Value.self, from: data), data)
        } catch {
            return .damaged(error.localizedDescription)
        }
    }

    /// Moves a file that is no use away, so that the next save doesn't overwrite it. For the note.
    private func setAside(_ read: Read, _ url: URL) -> String {
        if case .missing = read { return "" }
        let name = url.deletingPathExtension().lastPathComponent
        let aside = url.deletingLastPathComponent()
            .appendingPathComponent("\(name)-unreadable-\(Int(Date().timeIntervalSince1970)).json")
        do {
            try FileManager.default.moveItem(at: url, to: aside)
            return ", kept as \(aside.lastPathComponent)"
        } catch {
            return ", not kept: \(error.localizedDescription)"
        }
    }
}
