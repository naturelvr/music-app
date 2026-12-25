import CVela
import Foundation

/// One of the person's playlists, as the iPhone saves it (`Sources/Playback/Playlists.swift`, which needs UIKit).
struct Playlist: Decodable, Sendable {
    struct Entry: Decodable, Sendable { var song: Song }
    let id: UUID
    var name: String
    let createdAt: Date
    var songs: [Entry]

    /// Each song once, newest first.
    var list: [Song] { PlaylistEditing.deduplicated(songs, key: \.song.videoID).map(\.song) }
}

/// The account's library as it was last seen, and the laptop's own copy of it (LINUX.md 24). It is only read here.
@MainActor
final class Library {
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
        var plays = ""
    }

    /// What the copy holds.
    private struct Index: Codable, Equatable {
        struct Part: Codable, Equatable {
            var savedAt: String
            var file: String
        }
        var savedAt: String?
        var parts: [String: Part] = [:]
    }

    private struct Row: Decodable {
        let name: String
        let saved_at: String
    }

    private(set) var contents = Contents()
    private(set) var likedIDs: Set<String> = []
    private var index = Index()
    private let host: Host
    private let book: SongBook
    private let folder: URL
    private var indexFile: URL { folder.appending(path: "index.json") }
    /// Counts sign-outs: what was asked before one doesn't come in after it.
    private var round = 0
    /// Something changed.
    var onChange: () -> Void = {}

    nonisolated init(host: Host, book: SongBook, folder: URL) {
        self.host = host
        self.book = book
        self.folder = folder.appending(path: "library", directoryHint: .isDirectory)
    }

    // MARK: The copy

    func load() async {
        guard let data = try? Data(contentsOf: indexFile), let index = try? JSONDecoder().decode(Index.self, from: data) else { return }
        self.index = index
        take(await Self.read(index, folder))
        tell()
    }

    func clear() {
        round += 1
        index = Index()
        take(Contents())
        try? FileManager.default.removeItem(at: folder)
    }

    private func take(_ new: Contents) {
        contents = new
        likedIDs = Set(new.liked.map(\.videoID))
    }

    // MARK: The server

    /// Only what the laptop shows.
    private static func isUsed(_ name: String) -> Bool {
        switch LibraryKind.of(name) {
        case .profile, .liked, .collections, .playlists, .history, .plays: true
        default: false
        }
    }

    /// Someone signed in: name and photo. True: nothing is saved in this account.
    func begin() async throws(ServerProblem) -> Bool {
        let rows = try await rows()
        let first = rows.filter { LibraryKind.of($0.name) == .profile }
        if !first.isEmpty { _ = try await fetch(first, saved: nil, gone: []) }
        return rows.isEmpty
    }

    /// What changed since the last time. True: something did.
    @discardableResult
    func refresh(progress: (@MainActor (Double) -> Void)? = nil) async throws(ServerProblem) -> Bool {
        struct Saved: Decodable { let saved_at: String }
        // First when it was saved: what comes in meanwhile is seen the next time.
        let saved = try await AccountServer.shared.send(.library, for: [Saved].self).first?.saved_at
        guard saved != index.savedAt || saved == nil else { return false }
        let rows = try await rows().filter { Self.isUsed($0.name) }
        let here = index.parts
        let changed = rows.filter { here[$0.name]?.savedAt != $0.saved_at }
        let names = Set(rows.map(\.name))
        let gone = here.keys.filter { !names.contains($0) }
        guard !(changed.isEmpty && gone.isEmpty) else {
            index.savedAt = saved
            store()
            return false
        }
        return try await fetch(changed, saved: saved, gone: gone, progress: progress)
    }

    /// The names of all parts, and when each was saved.
    private func rows() async throws(ServerProblem) -> [Row] {
        var all: [Row] = []
        while true {
            var call = ServerCall.partNames(from: all.count)
            call.query = call.query.map { $0.name == "select" ? URLQueryItem(name: "select", value: "name,saved_at") : $0 }
            let rows = try await AccountServer.shared.send(call, for: [Row].self)
            all += rows
            if rows.count < ServerCall.rowsAtOnce { return all }
        }
    }

    private func fetch(_ rows: [Row], saved: String?, gone: [String], progress: (@MainActor (Double) -> Void)? = nil) async throws(ServerProblem) -> Bool {
        let round = round, folder = folder
        Private.makeFolder(folder)
        var parts: [String: Index.Part] = [:]
        // Lists and pictures many at once, long histories a few, as on the iPhone.
        let groups = LibraryParts.groups(rows, size: { LibraryKind.of($0.name) == .plays ? 100_000 : 30_000 })
        var done = 0
        for group in groups {
            let answer = try await AccountServer.shared.send(.parts(group.map(\.name)), for: [ServerPart].self)
            let times = Dictionary(group.map { ($0.name, $0.saved_at) }) { first, _ in first }
            guard round == self.round else { return false }
            let written = await Task.detached(priority: .userInitiated) {
                answer.compactMap { part -> (String, Index.Part)? in
                    guard let time = times[part.name], let data = Self.unpacked(part) else { return nil }
                    // Another name with each change: the window keeps pictures by their address.
                    let file = part.name.replacingOccurrences(of: ":", with: "-") + "." + time.filter { $0.isNumber }
                    Private.write(data, to: folder.appending(path: file))
                    return (part.name, Index.Part(savedAt: time, file: file))
                }
            }.value
            for (name, part) in written { parts[name] = part }
            done += group.count
            progress?(Double(done) / Double(rows.count))
        }
        var new = index
        for name in gone { new.parts[name] = nil }
        new.parts.merge(parts) { $1 }
        // A part that didn't come is asked for the next time.
        new.savedAt = parts.count == rows.count ? saved : nil
        let read = await Self.read(new, folder)
        guard round == self.round else { return false }
        let old = index.parts.values.map(\.file), kept = Set(new.parts.values.map(\.file))
        index = new
        store()
        for file in old where !kept.contains(file) { try? FileManager.default.removeItem(at: folder.appending(path: file)) }
        take(read)
        Log.write("library: \(parts.count) of \(rows.count) parts came, \(gone.count) gone")
        tell()
        onChange()
        return true
    }

    private func store() {
        guard let data = try? JSONEncoder().encode(index) else { return }
        Private.write(data, to: indexFile)
    }

    nonisolated private static func isPicture(_ name: String) -> Bool { name == LibraryParts.photo || LibraryParts.coverID(name) != nil }

    nonisolated private static func unpacked(_ part: ServerPart) -> Data? {
        guard let data = Data(base64Encoded: part.data) else { return nil }
        if isPicture(part.name) { return data }
        var out: UnsafeMutablePointer<UInt8>?
        let size = data.withUnsafeBytes { laptop_unpack($0.bindMemory(to: UInt8.self).baseAddress, Int64(data.count), &out) }
        // As on the iPhone: what isn't packed is taken as it is.
        guard size >= 0, let out else { return data }
        return Data(bytesNoCopy: out, count: Int(size), deallocator: .free)
    }

    nonisolated private static func read(_ index: Index, _ folder: URL) async -> Contents {
        await Task.detached(priority: .userInitiated) {
            struct Profile: Decodable { var name: String? }
            struct Collections: Decodable {
                var artists: [SavedArtist]
                var albums: [SavedAlbum]
                var playlists: [SavedPlaylist]
            }
            func data(_ name: String) -> Data? { index.parts[name].flatMap { try? Data(contentsOf: folder.appending(path: $0.file)) } }
            func value<Value: Decodable>(_ name: String, _ type: Value.Type) -> Value? {
                guard let data = data(name) else { return nil }
                let value = try? JSONDecoder().decode(type, from: data)
                if value == nil { Log.write("library: \(name) can't be read") }
                return value
            }
            var all = Contents()
            all.name = value(LibraryKind.profile.rawValue, Profile.self)?.name.flatMap(ProfileRules.cleaned)
            all.photo = index.parts[LibraryParts.photo].map { folder.appending(path: $0.file) }
            all.liked = (value(LibraryKind.liked.rawValue, [LikedSongs.Entry].self) ?? []).sorted { $0.likedAt > $1.likedAt }
            let collections = value(LibraryKind.collections.rawValue, Collections.self)
            all.artists = collections?.artists ?? []
            all.albums = collections?.albums ?? []
            all.saved = collections?.playlists ?? []
            all.history = (value(LibraryKind.history.rawValue, [PlayHistory.Entry].self) ?? []).sorted { $0.lastPlayed > $1.lastPlayed }
            for (name, part) in index.parts.sorted(by: { $0.key < $1.key }) {
                switch LibraryKind.of(name) {
                case .playlists:
                    if let id = LibraryParts.coverID(name) {
                        all.covers[id] = folder.appending(path: part.file)
                    } else if let playlist = value(name, Playlist.self) {
                        all.playlists.append(playlist)
                    }
                case .plays: all.plays += String(decoding: data(name) ?? Data(), as: UTF8.self)
                default: break
                }
            }
            all.playlists.sort { $0.createdAt > $1.createdAt }
            return all
        }.value
    }

    // MARK: The Library page and the stars

    /// Four covers, or one; a photo picked for it comes first.
    func pictures(_ playlist: Playlist, width: Double) -> [String: Any] {
        if let photo = contents.covers[playlist.id] { return ["covers": [photo.absoluteString]] }
        return switch playlist.collage {
        case .placeholder: ["covers": [String]()]
        case let .single(address): ["covers": book.covers(address, width: width)]
        case let .grid(addresses): ["covers": [String](), "grid": addresses.map { book.covers($0, width: width / 2) }]
        }
    }

    func tell() {
        let width = 200.0
        func item(_ kind: String, _ id: String, _ title: String, _ line: [String], _ added: Date, _ pictures: [String: Any]) -> [String: Any] {
            ["kind": kind, "id": id, "title": title, "line": line.filter { !$0.isEmpty }.joined(separator: " • "),
             "added": added.timeIntervalSince1970].merging(pictures) { $1 }
        }
        var items: [[String: Any]] = []
        for playlist in contents.playlists {
            items.append(item("mine", playlist.id.uuidString, playlist.name, ["Playlist", contents.name ?? ""], playlist.createdAt, pictures(playlist, width: width)))
        }
        for artist in contents.artists {
            items.append(item("artist", artist.id, artist.name, ["Artist"], artist.savedAt, ["covers": book.covers(artist.photoURL, width: width)]))
        }
        for album in contents.albums {
            items.append(item("album", album.id, album.title, [album.kind.text, album.artist], album.savedAt, ["covers": book.covers(album.artworkURL, width: width)]))
        }
        for saved in contents.saved {
            items.append(item("playlist", saved.id, saved.title, ["Playlist", saved.owner], saved.savedAt, ["covers": book.covers(saved.artworkURL, width: width)]))
        }
        host.send(["type": "library", "items": items, "likes": contents.liked.map(\.videoID), "follows": contents.artists.map(\.id)])
    }
}

extension Playlist {
    var collage: CollageSelection { .make(covers: list.lazy.map { $0.artworkURL?.absoluteString }) }
}
