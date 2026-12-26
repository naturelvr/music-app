import CryptoKit
import Foundation

/// How the app's lists are written as parts.
enum LibraryParcel {
    struct Collections: Codable, Sendable {
        var artists: [SavedArtist]
        var albums: [SavedAlbum]
        var playlists: [SavedPlaylist]
    }

    static func encoded(_ value: some Encodable) -> Data? {
        let encoder = JSONEncoder()
        // The same contents always give the same hash.
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(value)
    }

    static func hash(_ contents: Data) -> String {
        SHA256.hash(data: contents).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    static func isPicture(_ name: String) -> Bool {
        name == LibraryParts.photo || LibraryParts.coverID(name) != nil
    }

    /// Text gets much smaller; a JPEG wouldn't.
    static func pack(_ name: String, _ contents: Data) -> String {
        let small = isPicture(name) ? contents : (try? (contents as NSData).compressed(using: .zlib) as Data)
        return (small ?? contents).base64EncodedString()
    }

    static func unpack(_ part: ServerPart) -> Data? { unpack(part.name, part.data) }

    static func unpack(_ name: String, _ text: String) -> Data? {
        guard let data = Data(base64Encoded: text) else { return nil }
        if isPicture(name) { return data }
        return (try? (data as NSData).decompressed(using: .zlib) as Data) ?? data
    }
}

/// Parts whose contents are others now, read for the app's lists (0.58.0). Made away from the main thread.
struct LibraryNews: Sendable {
    var profile: BackupProfile?
    var photo: Data?
    var isPhotoGone = false
    var settings: BackupSettings?
    var liked: [LikedSongs.Entry]?
    var collections: LibraryParcel.Collections?
    var playlists: [Playlist] = []
    var playlistsGone: Set<UUID> = []
    var covers: [UUID: Data] = [:]
    var coversGone: Set<UUID> = []
    var history: [PlayHistory.Entry]?
    var searches: [RecentSearch]?
    /// Lines of the play log.
    var plays: [String] = []
    var imported: [ImportService: ImportedPlays] = [:]
    var importedGone: Set<ImportService> = []

    /// What the lists will write for each part, so that it isn't taken for a change; nil: gone.
    var hashes: [String: String?] = [:]
    /// Left alone here; they stay in the account.
    var unread: [String] = []

    init(_ names: some Sequence<String>, in book: SyncBook) {
        for name in names { read(name, book[name]) }
    }

    private mutating func read(_ name: String, _ data: Data?) {
        func value<Value: Decodable>(_ type: Value.Type) -> Value? {
            data.flatMap { try? JSONDecoder().decode(type, from: $0) }
        }
        /// False: it can't be read.
        func know(_ value: (some Encodable)?) -> Bool {
            guard let made = value.flatMap({ LibraryParcel.encoded($0) }) else { return false }
            hashes.updateValue(LibraryParcel.hash(made), forKey: name)
            return true
        }
        func isGone() -> Bool {
            guard data == nil else { return false }
            hashes.updateValue(nil, forKey: name)
            return true
        }

        var isRead = true
        switch LibraryKind.of(name) {
        case .profile where name == LibraryParts.photo:
            // The picture may not go into its file: `LibraryLists` says what it has.
            photo = data
            isPhotoGone = data == nil
        case .profile:
            var came = value(BackupProfile.self)
            let name = came?.name.flatMap(ProfileRules.cleaned)
            came?.name = name
            profile = came
            isRead = know(came)
        case .settings:
            settings = value(BackupSettings.self)
            isRead = settings != nil
        case .liked:
            liked = value([LikedSongs.Entry].self)
            isRead = know(liked)
        case .collections:
            collections = value(LibraryParcel.Collections.self)
            isRead = know(collections)
        case .playlists:
            if let id = LibraryParts.coverID(name) {
                if let data { covers[id] = data } else { coversGone.insert(id) }
            } else if let id = UUID(uuidString: String(name.dropFirst(9))) {
                if isGone() {
                    playlistsGone.insert(id)
                } else if var playlist = value(Playlist.self), playlist.id == id {
                    playlist.coverFile = nil
                    playlist.songs = PlaylistEditing.deduplicated(playlist.songs, key: \.videoId)
                    playlists.append(playlist)
                    isRead = know(playlist)
                } else {
                    isRead = false
                }
            }
        case .history:
            history = value([PlayHistory.Entry].self)
            isRead = know(history)
        case .searches:
            searches = value([RecentSearch].self)
            isRead = know(searches)
        case .plays:
            plays += String(decoding: data ?? Data(), as: UTF8.self).split(separator: "\n").map(String.init)
        case .imported:
            guard let service = ImportService.allCases.first(where: { LibraryParts.imported($0.rawValue) == name }) else { return }
            if isGone() {
                importedGone.insert(service)
            } else {
                imported[service] = value(ImportedPlays.self)
                isRead = know(imported[service])
            }
        // From a newer Vela.
        case nil: break
        }
        if !isRead { unread.append(name) }
    }
}

/// The app's own lists, for the keeper: what is in them, and what came from another device goes into them.
@MainActor
struct LibraryLists {
    let backup: Backup
    /// Not in a backup, only in the account.
    let recents: RecentSearches

    struct Look: Sendable {
        var parts: [String: SyncDesk.Here] = [:]
        /// There, but not to be opened now: not gone.
        var closed: Set<String> = []
        /// Plays the log here lost.
        var lostPlays: [String] = []
    }

    func isLoaded() async -> Bool {
        await backup.isLoaded() && Profile.shared.isLoaded && recents.isLoaded
    }

    /// Everything is on the disk.
    func written() async {
        await backup.likes.written()
        await backup.collections.written()
        await backup.playlists.written()
        await backup.history.written()
        await backup.imported.written()
        await recents.written()
        await Profile.shared.written()
    }

    /// Lists whose files were lost, or never there.
    var new: Set<LibraryKind> {
        var kinds: Set<LibraryKind> = []
        if backup.likes.isNew, backup.likes.isEmpty { kinds.insert(.liked) }
        if backup.collections.isNew, backup.collections.artists.isEmpty, backup.collections.albums.isEmpty, backup.collections.playlists.isEmpty {
            kinds.insert(.collections)
        }
        if backup.playlists.isNew, backup.playlists.all.isEmpty { kinds.insert(.playlists) }
        if backup.history.isNew, backup.history.entries.isEmpty { kinds.insert(.history) }
        if recents.isNew, recents.entries.isEmpty { kinds.insert(.searches) }
        return kinds
    }

    static func settingsHash() -> String? {
        LibraryParcel.encoded(BackupSettings.current()).map(LibraryParcel.hash)
    }

    // MARK: What is in them

    /// `book`: whose plays are known already. `device`: names the parts with the plays of this one.
    func look(_ kinds: Set<LibraryKind>, _ book: SyncBook, device: UUID) async -> Look {
        let profile = kinds.contains(.profile) ? BackupProfile(name: Profile.shared.name) : nil
        let photo = kinds.contains(.profile) ? Profile.shared.photoURL : nil
        let settings = kinds.contains(.settings) ? BackupSettings.current() : nil
        let liked = kinds.contains(.liked) ? backup.likes.entries : nil
        let collections = !kinds.contains(.collections) ? nil
            : LibraryParcel.Collections(artists: backup.collections.artists, albums: backup.collections.albums,
                                        playlists: backup.collections.playlists)
        let playlists = kinds.contains(.playlists) ? backup.playlists.all : []
        let covers = kinds.contains(.playlists) ? backup.playlists.coverURLs : [:]
        let history = kinds.contains(.history) ? backup.history.entries : nil
        let searches = kinds.contains(.searches) ? recents.entries : nil
        let log = kinds.contains(.plays) ? await backup.history.log.text() : nil
        let imported = kinds.contains(.imported) ? await backup.imported.contents() : nil
        return await Task.detached(priority: .utility) {
            var look = Look()
            func put(_ name: String, _ data: Data) {
                look.parts[name] = SyncDesk.Here(data: data, hash: LibraryParcel.hash(data))
            }
            func add(_ name: String, _ value: (some Encodable)?) {
                if let data = value.flatMap({ LibraryParcel.encoded($0) }) { put(name, data) }
            }
            func add(_ name: String, at url: URL?) {
                guard let url else { return }
                if let data = try? Data(contentsOf: url) {
                    put(name, data)
                } else if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
                    look.closed.insert(name)
                }
            }
            add(LibraryKind.profile.rawValue, profile)
            add(LibraryParts.photo, at: photo)
            add(LibraryKind.settings.rawValue, settings)
            add(LibraryKind.liked.rawValue, liked)
            add(LibraryKind.collections.rawValue, collections)
            for var playlist in playlists {
                // The name of a file on this iPhone.
                playlist.coverFile = nil
                add(LibraryParts.playlist(playlist.id), playlist)
                add(LibraryParts.cover(playlist.id), at: covers[playlist.id.uuidString])
            }
            add(LibraryKind.history.rawValue, history)
            add(LibraryKind.searches.rawValue, searches)
            if let log {
                let name = SyncPlays.name(of: device)
                func texts(_ isWanted: (String) -> Bool) -> [String] {
                    book.names.filter { LibraryKind.of($0) == .plays && isWanted($0) }.compactMap { book[$0].map { String(decoding: $0, as: UTF8.self) } }
                }
                look.lostPlays = SyncPlays.lost(from: log, own: texts { SyncPlays.isOwn($0, name) })
                let whole = look.lostPlays.isEmpty ? log : look.lostPlays.joined(separator: "\n") + "\n" + log
                for (part, text) in SyncPlays.own(log: whole, others: texts { !SyncPlays.isOwn($0, name) }, device: name) {
                    put(part, Data(text.utf8))
                }
            }
            for service in imported?.services ?? [] { add(LibraryParts.imported(service.rawValue), imported?[service]) }
            return look
        }.value
    }

    // MARK: What came

    /// All at once, except the long lists. Returns the hash of every part the lists have now; nil: gone.
    func take(_ news: LibraryNews) -> [String: String?] {
        var hashes = news.hashes
        if let profile = news.profile { Profile.shared.take(name: profile.name) }
        if news.photo != nil || news.isPhotoGone {
            // Not written: the photo stays in the account, and isn't gone from there because it isn't here.
            let isThere = Profile.shared.take(photo: news.photo) && news.photo != nil
            hashes.updateValue(isThere ? news.photo.map(LibraryParcel.hash) : nil, forKey: LibraryParts.photo)
        }
        if let settings = news.settings {
            settings.replace()
            hashes.updateValue(Self.settingsHash(), forKey: LibraryKind.settings.rawValue)
        }
        if let liked = news.liked { backup.likes.replace(liked) }
        if let saved = news.collections { backup.collections.replace(artists: saved.artists, albums: saved.albums, playlists: saved.playlists) }
        if !(news.playlists.isEmpty && news.playlistsGone.isEmpty && news.covers.isEmpty && news.coversGone.isEmpty) {
            let stored = backup.playlists.take(news.playlists, deleted: news.playlistsGone, photos: news.covers, photosGone: news.coversGone)
            for (id, photo) in news.covers {
                hashes.updateValue(stored.contains(id) ? LibraryParcel.hash(photo) : nil, forKey: LibraryParts.cover(id))
            }
            for id in news.coversGone { hashes.updateValue(nil, forKey: LibraryParts.cover(id)) }
        }
        if let history = news.history { backup.history.replace(history) }
        if let searches = news.searches { recents.replace(searches) }
        return hashes
    }

    /// The play log and what was imported: only added to, or a list of their own.
    func takeLong(_ news: LibraryNews) async {
        for (service, plays) in news.imported { await backup.imported.replace(service, with: plays) }
        for service in news.importedGone { await backup.imported.replace(service, with: nil) }
        if !news.plays.isEmpty { await backup.history.log.addMissing(news.plays.joined(separator: "\n") + "\n") }
    }
}
