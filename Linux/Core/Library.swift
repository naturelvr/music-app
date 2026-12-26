import Foundation

/// One of the person's playlists, as the iPhone saves it (`Sources/Playback/Playlists.swift`, which needs UIKit).
struct Playlist: Decodable, Sendable {
    struct Entry: Decodable, Sendable { var song: Song }
    let id: UUID
    var name: String
    let createdAt: Date
    var songs: [Entry]
    var description: String?

    /// Each song once, newest first.
    var list: [Song] { PlaylistEditing.deduplicated(songs, key: \.song.videoID).map(\.song) }
}

/// The person's library for the window. `Shelf` keeps it and saves it; what is changed here comes back from there as `news`.
@MainActor
final class Library {
    let shelf: Shelf
    private(set) var contents = Shelf.Contents()
    private(set) var likedIDs: Set<String> = []
    /// False as long as an iPhone from before syncing saves to the account.
    private(set) var canChange = false
    private let host: Host
    private let book: SongBook
    private var round = 0
    private var handled = 0
    /// These parts are others now.
    var onChange: (Set<String>) -> Void = { _ in }
    /// Something was changed on this laptop; save it after so many seconds.
    var onEdit: (TimeInterval) -> Void = { _ in }

    nonisolated init(host: Host, book: SongBook, folder: URL) {
        self.host = host
        self.book = book
        shelf = Shelf(folder: folder)
        Task { @MainActor in
            for await news in shelf.news { take(news) }
        }
    }

    /// What `shelf` did until now is here too.
    func arrived() async {
        await shelf.settled()
        let last = await shelf.lastNews
        while handled < last { try? await Task.sleep(for: .milliseconds(2)) }
    }

    private func take(_ news: Shelf.News) {
        handled = news.number
        // From before someone signed out.
        guard news.round == round else { return }
        contents = news.contents
        if news.names.contains(LibraryKind.liked.rawValue) || news.names.isEmpty { likedIDs = Set(contents.liked.map(\.videoID)) }
        let isOther = canChange != news.canChange
        canChange = news.canChange
        // Every play is news too, but the window shows nothing of it here.
        let shown: Set<LibraryKind> = [.profile, .liked, .collections, .playlists]
        if isOther || news.names.isEmpty || !shown.isDisjoint(with: news.names.compactMap(LibraryKind.of)) { tell() }
        onChange(news.names)
        if let delay = news.delay { onEdit(delay) }
    }

    func clear() {
        round += 1
        contents = Shelf.Contents()
        likedIDs = []
        canChange = false
        shelf.perform { $0.clear() }
        tell()
    }

    // MARK: Changes, by the iPhone app's rules

    private func edit(_ name: String, _ change: @escaping @Sendable (SyncValue?) -> SyncValue?) {
        shelf.perform { $0.edit(name, change) }
    }

    private static func now() -> SyncValue { .number(Date.now.timeIntervalSinceReferenceDate) }

    private nonisolated static func fields(_ all: [String: SyncValue?]) -> SyncValue { .object(all.compactMapValues { $0 }) }

    /// Puts it on top, or takes it out.
    private nonisolated static func list(_ old: SyncValue?, _ item: SyncValue, by key: String, isIn: Bool) -> SyncValue {
        let list = old?.list ?? []
        guard isIn else { return .list(list.filter { $0[key] != item[key] }) }
        return list.contains { $0[key] == item[key] } ? .list(list) : .list([item] + list)
    }

    nonisolated static func liked(_ song: Song, at date: Date) -> SyncValue {
        fields(["videoID": .text(song.videoID), "title": .text(song.title), "artist": .text(song.artist), "album": song.album.map { .text($0) },
                "duration": song.duration.map { .text($0) }, "artworkURL": song.artworkURL.map { .text($0.absoluteString) },
                "isExplicit": .yes(song.isExplicit), "likedAt": .number(date.timeIntervalSinceReferenceDate)])
    }

    func like(_ song: Song, _ isIn: Bool) {
        let item = Self.liked(song, at: .now)
        edit(LibraryKind.liked.rawValue) { Self.list($0, item, by: "videoID", isIn: isIn) }
    }

    /// Follow, or + for an album or playlist.
    func keep(_ thing: SearchItem, _ isIn: Bool) {
        let place: String, item: SyncValue
        func text(_ value: String?) -> SyncValue? { value.map { .text($0) } }
        switch thing {
        case .song: return
        case let .artist(artist):
            place = "artists"
            item = Self.fields(["id": .text(artist.id), "name": .text(artist.name), "photoURL": text(artist.photoURL), "savedAt": Self.now()])
        case let .album(album):
            let release = album.release
            place = "albums"
            item = Self.fields(["id": .text(release.id), "title": .text(release.title), "artist": .text(album.artist), "artistID": text(album.artistID),
                                "kind": .text(release.kind.rawValue), "year": release.year.map { .whole($0) }, "artworkURL": text(release.artworkURL),
                                "savedAt": Self.now()])
        case let .playlist(playlist):
            place = "playlists"
            item = Self.fields(["id": .text(playlist.id), "title": .text(playlist.title), "owner": .text(playlist.owner),
                                "artworkURL": text(playlist.artworkURL), "savedAt": Self.now()])
        }
        edit(LibraryKind.collections.rawValue) { old in
            var all = old ?? .object(["artists": .list([]), "albums": .list([]), "playlists": .list([])])
            all[place] = Self.list(all[place], item, by: "id", isIn: isIn)
            return all
        }
    }

    /// The first one picked stands first. False: nothing changed.
    func follow(_ picked: [BrowseArtist], insteadOf before: Set<String>) -> Bool {
        let ids = Set(picked.map(\.id)), known = Set(contents.artists.map(\.id))
        let new = picked.filter { !known.contains($0.id) }, gone = before.subtracting(ids).intersection(known)
        guard !(new.isEmpty && gone.isEmpty) else { return false }
        let now = Date.now.timeIntervalSinceReferenceDate
        let items = new.enumerated().map { index, artist in
            Self.fields(["id": .text(artist.id), "name": .text(artist.name), "photoURL": artist.photoURL.map { .text($0) },
                         "savedAt": .number(now - Double(index) / 1000)])
        }
        edit(LibraryKind.collections.rawValue) { old in
            var all = old ?? .object(["artists": .list([]), "albums": .list([]), "playlists": .list([])])
            all["artists"] = .list(items + (all["artists"]?.list ?? []).filter { !gone.contains($0["id"]?.text ?? "") })
            return all
        }
        return true
    }

    /// `photo`: a new one, or nil to keep what is there.
    func profile(name: String, photo: Data?) {
        let name = ProfileRules.cleaned(name)
        if name != contents.name {
            edit(LibraryKind.profile.rawValue) { old in
                var profile = old ?? .object([:])
                profile["name"] = name.map { .text($0) }
                return profile
            }
        }
        if let photo { shelf.perform { $0.put(LibraryParts.photo, photo) } }
    }

    // MARK: Playlists

    var suggestedName: String { PlaylistNaming.suggestedName(existing: contents.playlists.map(\.name)) }

    /// `song`: goes into it at once. Gives its ID.
    func newPlaylist(_ typed: String, with song: Song?) -> (id: UUID, name: String) {
        let id = UUID(), now = Self.now()
        let name = PlaylistNaming.finalName(typed: typed, existing: contents.playlists.map(\.name))
        let songs = song.flatMap { SyncValue(of: $0) }.map { [SyncValue.object(["song": $0, "addedAt": now])] } ?? []
        edit(LibraryParts.playlist(id)) { _ in
            .object(["id": .text(id.uuidString), "name": .text(name), "createdAt": now, "songs": .list(songs)])
        }
        return (id, name)
    }

    private func editSongs(_ id: UUID, _ change: @escaping @Sendable ([SyncValue]) -> [SyncValue]) {
        edit(LibraryParts.playlist(id)) { old in
            guard var playlist = old else { return nil }
            playlist["songs"] = .list(change(playlist["songs"]?.list ?? []))
            return playlist
        }
    }

    private nonisolated static func key(_ song: SyncValue) -> String { song["song"]?["videoID"]?.text ?? "" }

    func put(_ song: Song, in id: UUID, _ isIn: Bool) {
        guard let value = SyncValue(of: song) else { return }
        let item = SyncValue.object(["song": value, "addedAt": Self.now()])
        editSongs(id) { isIn ? PlaylistEditing.adding(item, to: $0, key: Self.key).list : PlaylistEditing.removing(song.videoID, from: $0, key: Self.key).list }
    }

    /// Edit playlist's Save. `opened`: what it began with; songs that came in meanwhile stay on top.
    func reorder(_ id: UUID, opened: [String], order: [String]) {
        editSongs(id) { songs in
            let byID = Dictionary(songs.map { (Self.key($0), $0) }) { first, _ in first }, opened = Set(opened)
            return songs.filter { !opened.contains(Self.key($0)) } + order.compactMap { byID[$0] }
        }
    }

    /// Name & details' Save. `cover`: a new photo, or nil to keep what is there.
    func details(_ id: UUID, name: String, description: String, cover: Data?) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines), text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        edit(LibraryParts.playlist(id)) { old in
            guard var playlist = old else { return nil }
            playlist["name"] = .text(name)
            playlist["description"] = text.isEmpty ? nil : .text(text)
            return playlist
        }
        if let cover { shelf.perform { $0.put(LibraryParts.cover(id), cover) } }
    }

    func delete(_ id: UUID) {
        shelf.perform {
            $0.put(LibraryParts.playlist(id), nil)
            $0.put(LibraryParts.cover(id), nil)
        }
    }

    // MARK: Import

    /// Songs in playlists and likes, only what is missing. Gives the playlists' IDs.
    func add(_ lists: [ImportedList], liked: [(song: Song, likedAt: Date?)], besideOthers: Bool) async -> [UUID?] {
        await withCheckedContinuation { continuation in
            shelf.perform {
                $0.likeImported(liked, besideOthers: besideOthers, now: .now)
                continuation.resume(returning: $0.addImported(lists, at: .now))
            }
        }
    }

    /// Returns when it is on the disk.
    func add(_ plays: ImportedPlays, from service: ImportService) async {
        shelf.perform { $0.addPlays(plays, from: service) }
        await shelf.settled()
    }

    func removeImported(_ service: ImportService) { shelf.perform { $0.put(LibraryParts.imported(service.rawValue), nil) } }

    // MARK: What was played and searched, and the settings

    func save(_ searches: [RecentSearch]) {
        guard let value = SyncValue(of: searches) else { return }
        shelf.perform { $0.put(LibraryKind.searches.rawValue, value.data) }
    }

    /// `name`: a field of the iPhone's settings (`BackupSettings`), "values." for its own list.
    func set(_ name: String, _ value: SyncValue) {
        edit(LibraryKind.settings.rawValue) { old in
            var all = old ?? .object(["values": .object([:])])
            if name.hasPrefix("values.") {
                var values = all["values"] ?? .object([:])
                values[String(name.dropFirst(7))] = value
                all["values"] = values
            } else {
                all[name] = value
            }
            return all
        }
    }

    /// Goes to the top of the history, and into the log of all plays.
    nonisolated func played(_ song: Song, _ play: UUID, byAutoplay: Bool, at time: Date) {
        shelf.perform { shelf in
            shelf.edit(LibraryKind.history.rawValue) { Self.history($0, song, time) }
            shelf.addPlay(PlayLines.play(play, song, byAutoplay: byAutoplay, at: time))
        }
    }

    nonisolated func heard(_ play: UUID, seconds: Double, endedByNext: Bool) {
        shelf.perform { $0.addPlay(PlayLines.heard(play, seconds: seconds, endedByNext: endedByNext)) }
    }

    private nonisolated static func history(_ old: SyncValue?, _ song: Song, _ time: Date) -> SyncValue {
        var list = old?.list ?? []
        let place = list.firstIndex { $0["videoID"]?.text == song.videoID }
        var entry = place.map { list.remove(at: $0) } ?? .object(["videoID": .text(song.videoID), "playCount": .whole(0)])
        entry["title"] = .text(song.title)
        entry["artist"] = .text(song.artist)
        if let album = song.album { entry["album"] = .text(album) }
        if let duration = song.duration { entry["duration"] = .text(duration) }
        if let cover = song.artworkURL { entry["artworkURL"] = .text(cover.absoluteString) }
        entry["playCount"] = .whole(Int(entry["playCount"]?.double ?? 0) + 1)
        entry["lastPlayed"] = .number(time.timeIntervalSinceReferenceDate)
        return .list(Array(([entry] + list).prefix(SyncMerge.mostHistory)))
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
            book.keep(.artist(BrowseArtist(id: artist.id, name: artist.name, photoURL: artist.photoURL)))
            items.append(item("artist", artist.id, artist.name, ["Artist"], artist.savedAt, ["covers": book.covers(artist.photoURL, width: width)]))
        }
        for album in contents.albums {
            let release = BrowseRelease(id: album.id, title: album.title, kind: album.kind, year: album.year, artworkURL: album.artworkURL)
            book.keep(.album(SearchAlbum(release: release, artist: album.artist, artistID: album.artistID, isExplicit: false)))
            items.append(item("album", album.id, album.title, [album.kind.text, album.artist], album.savedAt, ["covers": book.covers(album.artworkURL, width: width)]))
        }
        for saved in contents.saved {
            book.keep(.playlist(SearchPlaylist(id: saved.id, title: saved.title, owner: saved.owner, artworkURL: saved.artworkURL)))
            items.append(item("playlist", saved.id, saved.title, ["Playlist", saved.owner], saved.savedAt, ["covers": book.covers(saved.artworkURL, width: width)]))
        }
        host.send(["type": "library", "items": items, "likes": contents.liked.map(\.videoID), "canChange": canChange, "newName": suggestedName,
                   "lists": contents.playlists.map { ["id": $0.id.uuidString, "name": $0.name, "about": $0.description ?? "", "songs": $0.songs.map(\.song.videoID)] as [String: Any] }])
    }
}

extension Playlist {
    var collage: CollageSelection { .make(covers: list.lazy.map { $0.artworkURL?.absoluteString }) }
}
