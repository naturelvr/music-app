import Foundation

/// The queue and the place in it, kept on the laptop: Vela opens where it was closed, with or without a connection, and whether the
/// account syncs or not. With an account that syncs, a newer queue from another device replaces it (`fetchQueue`).
extension Engine {
    /// The queue is written only when it changes; the place often.
    private struct Songs: Codable {
        let version: UUID
        let queue: Shared
    }
    struct Left: Codable {
        let place: QueuePlace
        /// Who began it and when, by the rules of `PlayingDevice`. Empty: the account doesn't sync.
        let starter: String
        let started: Int
    }
    struct Keeping {
        var task: Task<Void, Never>?
        var version: UUID?
        var position = 0.0
    }

    private static let every = 5.0
    private var songsFile: URL { folder.appending(path: "queue.json") }
    private var placeFile: URL { folder.appending(path: "place.json") }

    func keepSoon() {
        guard current != nil, keeping.task == nil else { return }
        keeping.task = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            keeping.task = nil
            keep()
        }
    }

    func keepIfDue() {
        if abs(position - keeping.position) >= Self.every { keepSoon() }
    }

    func keep() {
        guard let place = place() else { return }
        let version = named()
        if version != keeping.version {
            guard let data = try? JSONEncoder().encode(Songs(version: version, queue: shared())) else { return }
            Private.write(data, to: songsFile)
            keeping.version = version
        }
        keeping.position = place.position
        let left = Left(place: place, starter: rules?.starter ?? left?.starter ?? "", started: rules?.started ?? left?.started ?? 0)
        if let data = try? JSONEncoder().encode(left) { Private.write(data, to: placeFile) }
    }

    /// Paused, as on the iPhone.
    func comeBack() {
        guard current == nil, let data = try? Data(contentsOf: songsFile), let songs = try? JSONDecoder().decode(Songs.self, from: data),
              !songs.queue.entries.isEmpty else { return }
        let known = (try? Data(contentsOf: placeFile)).flatMap { try? JSONDecoder().decode(Left.self, from: $0) }
        let place = known.flatMap { left in songs.queue.entries.contains { $0.id == left.place.entry } ? left.place : nil }
        left = known ?? Left(place: QueuePlace(entry: songs.queue.entries[0].id, position: 0), starter: "", started: 0)
        keeping.version = songs.version
        adopt(songs.queue, songs.version)
        index = queue.firstIndex { $0.id == place?.entry } ?? 0
        goOn(with: place)
        standBy(at: place?.position ?? 0)
        pausedAt = .now
        Log.write("resume: \(queue.count) songs, at \(Int(position)) s")
    }

    /// Pressed here: from now on it is this laptop's own.
    func touch(_ input: Input) {
        switch input {
        case .play, .playList, .add, .toggle, .next, .previous, .retry, .seek, .jump, .move, .remove, .clear, .shuffle, .repeats: left = nil
        default: break
        }
    }

    /// Signed out.
    func forgetKept() {
        keeping.task?.cancel()
        keeping = Keeping()
        left = nil
        for file in [songsFile, placeFile] { try? FileManager.default.removeItem(at: file) }
    }
}
