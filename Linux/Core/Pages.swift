import Foundation

/// The pages of artists, albums and playlists. What was loaded stays until Vela is closed.
@MainActor
final class Pages {
    /// The last four are the person's own: `mine` a playlist, `liked` the Liked Songs, `likedby` those of one artist, `mix` one of Home's.
    enum Kind: String {
        case artist, album, playlist, mine, liked, likedby, mix
        var isOwn: Bool { ![.artist, .album, .playlist].contains(self) }
    }

    @MainActor
    private final class Page {
        let id: String
        var artist: ArtistPage?
        var album: AlbumPage?
        var playlist: PlaylistPage?
        var songs: [Song] = []
        /// Further songs are on their way.
        var isWhole = true
        /// The cover's own colour, for the top of the page.
        var colour: [Double]?
        /// The album's artist.
        var face: String?
        var hasAll: Set<Group> = []
        /// The names the window asked with; all of them hear what comes later.
        var names: Set<String> = []
        init(id: String) { self.id = id }
    }

    /// An artist's rows of releases.
    enum Group: String { case albums, singles }

    private struct Missing: Error { let text: String }

    private let host: Host
    private let book: SongBook
    private let library: Library
    private let home: Home
    private var pages: [String: Page] = [:]
    private var loading: [String: Task<Page, any Error>] = [:]
    /// Artist and album of songs that didn't say.
    private var links: [String: SongLinks] = [:]

    nonisolated init(host: Host, book: SongBook, library: Library, home: Home) {
        self.host = host
        self.book = book
        self.library = library
        self.home = home
    }

    // MARK: Opening

    /// `id`: the page's own, or "song:" and a song's, for its artist or album.
    func open(_ kind: Kind, _ id: String) {
        let name = kind.rawValue + ":" + id
        if kind.isOwn {
            Task { await openOwn(kind, id, name) }
            return
        }
        Task {
            do {
                let page = try await page(kind, id)
                page.names.insert(name)
                send(page, kind, to: name)
            } catch {
                Log.write("\(name): \(BrowseFailure.detail(error))")
                host.send(["type": "pageFailed", "name": name, "text": (error as? Missing)?.text ?? BrowseFailure.message(error)])
                if BrowseFailure.isOffline(error) { LoadAgain.shared.whenOnline(name) { self.open(kind, id) } }
            }
        }
    }

    /// For Add to Queue without the page: nothing if it can't be loaded.
    func songs(_ kind: Kind, _ id: String) async -> [Song] {
        if kind.isOwn { return ownSongs(kind, id) ?? [] }
        guard let page = try? await page(kind, id) else { return [] }
        while !page.isWhole { try? await Task.sleep(for: .milliseconds(100)) }
        return page.songs
    }

    // MARK: The person's own

    private func ownSongs(_ kind: Kind, _ id: String) -> [Song]? {
        switch kind {
        case .liked: library.contents.liked.map(\.song)
        case .likedby: pages["artist:" + id]?.artist.map { liked(by: $0.name) }
        case .mine: library.contents.playlists.first { $0.id.uuidString == id }?.list
        case .mix: home.mixes.first { $0.id.uuidString == id }?.songs
        case .artist, .album, .playlist: nil
        }
    }

    private func liked(by artist: String) -> [Song] {
        library.contents.liked.filter { ArtistLogic.credits($0.artist, artist: artist) }.map(\.song)
    }

    /// Always as it is now, never from before.
    private func openOwn(_ kind: Kind, _ id: String, _ name: String) async {
        guard let songs = ownSongs(kind, id) else {
            return host.send(["type": "pageFailed", "name": name, "text": "This isn’t in your library any more."])
        }
        var message: [String: Any] = ["type": "page", "name": name, "id": id, "songs": songs.map { book.row($0) }, "count": songs.count, "whole": true]
        var cover: String?
        switch kind {
        case .liked:
            message["title"] = "Liked Songs"
            message["facts"] = [String]()
        case .likedby:
            let artist = pages["artist:" + id]?.artist
            message["title"] = artist?.name
            message["covers"] = book.covers(artist?.photoURL, width: 140)
            message["facts"] = ["Songs you liked"]
            cover = artist?.photoURL
        case .mine:
            guard let playlist = library.contents.playlists.first(where: { $0.id.uuidString == id }) else { return }
            message["title"] = playlist.name
            message["description"] = playlist.description ?? ""
            message["facts"] = library.contents.name.map { [$0] } ?? []
            message.merge(library.pictures(playlist, width: 140)) { $1 }
            cover = library.contents.covers[playlist.id]?.absoluteString ?? playlist.list.first { $0.artworkURL != nil }?.artworkURL?.absoluteString
        case .mix:
            guard let mix = home.mixes.first(where: { $0.id.uuidString == id }) else { return }
            message["title"] = mix.artist
            message["facts"] = [Home.pageLine(mix)]
            message.merge(home.pictures(mix, width: 140)) { $1 }
            cover = mix.covers.first
        case .artist, .album, .playlist: return
        }
        host.send(message)
        if let colour = await wash(of: cover) { host.send(["type": "pageColour", "name": name, "colour": colour]) }
    }

    /// The library changed: the artists' pages say how many of their songs are liked.
    func libraryChanged() {
        for page in pages.values {
            if let artist = page.artist { tell(page, ["type": "pageLiked", "liked": liked(by: artist.name).count]) }
        }
    }

    private func page(_ kind: Kind, _ asked: String) async throws -> Page {
        let id = try await pageID(kind, asked)
        let key = kind.rawValue + ":" + id
        if let page = pages[key] { return page }
        if let task = loading[key] { return try await task.value }
        let task = Task { try await load(kind, id) }
        loading[key] = task
        defer { loading[key] = nil }
        let page = try await task.value
        if pages[key] == nil {
            pages[key] = page
            finish(page, kind)
        }
        return page
    }

    private func pageID(_ kind: Kind, _ asked: String) async throws -> String {
        guard asked.hasPrefix("song:") else { return asked }
        let song = String(asked.dropFirst(5))
        let known = links[song]
        let found = if let known { known } else { try await YTMusicBrowse.songLinks(videoID: song) }
        links[song] = found
        guard let id = kind == .album ? found.albumID : found.artistID else {
            throw Missing(text: kind == .album ? ArtistStrings.noAlbum : ArtistStrings.noArtist)
        }
        return id
    }

    private func load(_ kind: Kind, _ id: String) async throws -> Page {
        let page = Page(id: id)
        switch kind {
        case .artist:
            let artist = try await YTMusicBrowse.artist(id)
            page.artist = artist
            page.songs = artist.topSongs.map { Song($0) }
            page.isWhole = artist.topSongsLink == nil
        case .album:
            let album = try await YTMusicBrowse.album(id)
            page.album = album
            page.songs = album.tracks.map { track in
                var track = track
                if track.artist.isEmpty { track.artist = album.artist }
                if track.artistID == nil { track.artistID = album.artistID }
                if track.album == nil { track.album = album.title }
                if track.albumID == nil { track.albumID = id }
                return Song(track, cover: album.artworkURL)
            }
        case .playlist:
            let playlist = try await YTMusicBrowse.playlist(id)
            page.playlist = playlist
            page.songs = playlist.tracks.map { Song($0) }
            page.isWhole = playlist.continuation == nil
        case .mine, .liked, .likedby, .mix: break
        }
        Log.write("\(kind.rawValue) \(id): \(page.songs.count) songs")
        return page
    }

    // MARK: What follows after the page is there

    private func finish(_ page: Page, _ kind: Kind) {
        switch kind {
        case .artist:
            guard let link = page.artist?.topSongsLink else { return }
            Task {
                if var all = try? await YTMusicBrowse.tracks(link), !all.isEmpty {
                    // Only the first list says how often a song was played.
                    let plays = Dictionary(page.artist?.topSongs.map { ($0.videoID, $0.plays) } ?? []) { first, _ in first }
                    for i in all.indices where all[i].plays == nil { all[i].plays = plays[all[i].videoID] ?? nil }
                    page.artist?.topSongs = all
                    page.songs = all.map { Song($0) }
                }
                page.isWhole = true
                tell(page, ["type": "pageSongs", "songs": rows(page), "from": 0, "whole": true])
            }
        case .album:
            colour(page, from: page.album?.artworkURL)
            guard let artist = page.album?.artistID else { return }
            // For the small photo, and so the artist's page opens at once.
            Task {
                page.face = (try? await self.page(.artist, artist))?.artist?.photoURL
                if page.face != nil { tell(page, ["type": "pageFace", "face": book.covers(page.face, width: 20)]) }
            }
        case .playlist:
            colour(page, from: page.playlist?.artworkURL)
            if !page.isWhole { Task { await loadRest(page) } }
        case .mine, .liked, .likedby, .mix: break
        }
    }

    /// At most this many pages of 100, as on the iPhone.
    private static let playlistPages = 20

    private func loadRest(_ page: Page) async {
        var count = 1
        while let token = page.playlist?.continuation, count < Self.playlistPages {
            do {
                let more = try await YTMusicBrowse.playlistMore(token)
                let from = page.songs.count
                page.songs += more.tracks.map { Song($0) }
                page.playlist?.continuation = more.continuation
                count += 1
                tell(page, ["type": "pageSongs", "songs": rows(page, from: from), "from": from,
                            "whole": more.continuation == nil || count == Self.playlistPages])
            } catch {
                Log.write("playlist \(page.id), page \(count + 1): \(BrowseFailure.detail(error))")
                if BrowseFailure.isOffline(error) {
                    await Connectivity.waitUntilOnline()
                    try? await Task.sleep(for: .seconds(1))
                    continue
                }
                tell(page, ["type": "pageSongs", "songs": [Any](), "from": page.songs.count, "whole": true])
                break
            }
        }
        page.isWhole = true
    }

    /// The whole row of albums or singles, once somebody drags towards its end.
    func more(_ group: Group, of id: String) {
        guard let page = pages["artist:" + id], let artist = page.artist, page.hasAll.insert(group).inserted,
              let link = group == .albums ? artist.albumsLink : artist.singlesLink else { return }
        Task {
            guard let all = try? await YTMusicBrowse.releases(link, defaultKind: group == .albums ? .album : .single) else {
                page.hasAll.remove(group)
                return
            }
            let shown = group == .albums ? artist.albums : artist.singles
            let known = Set(shown.map(\.id))
            let new = all.filter { !known.contains($0.id) }
            guard !new.isEmpty else { return }
            if group == .albums { page.artist?.albums += new } else { page.artist?.singles += new }
            note(page)
            tell(page, ["type": "pageReleases", "group": group.rawValue, "items": new.map(release)])
        }
    }

    private func colour(_ page: Page, from address: String?) {
        Task {
            guard let colour = await wash(of: address) else { return }
            page.colour = colour
            tell(page, ["type": "pageColour", "colour": colour])
        }
    }

    private func wash(of address: String?) async -> [Double]? {
        // Google's servers crop a small one; that is enough for a colour.
        guard let url = book.covers(address, width: 120).last.flatMap(URL.init(string:)) else { return nil }
        let data = url.isFileURL ? try? Data(contentsOf: url) : try? await URLSession.shared.data(from: url).0
        guard let data, host.keep(data, as: "page"), let colour = CoverLook.wash("page", host) else { return nil }
        return [colour.x, colour.y, colour.z]
    }

    // MARK: Messages

    private func tell(_ page: Page, _ message: [String: Any]) {
        for name in page.names { host.send(message.merging(["name": name]) { $1 }) }
    }

    private func send(_ page: Page, _ kind: Kind, to name: String) {
        var message: [String: Any] = ["type": "page", "name": name, "id": page.id, "songs": rows(page), "whole": page.isWhole]
        if let colour = page.colour { message["colour"] = colour }
        if let artist = page.artist {
            message["title"] = artist.name
            message["photo"] = book.covers(artist.photoURL, width: 1920, height: 800)
            message["face"] = book.covers(artist.photoURL, width: 48)
            message["listeners"] = artist.listeners ?? ""
            message["about"] = artist.about ?? ""
            message["liked"] = liked(by: artist.name).count
            message["albums"] = artist.albums.map(release)
            message["singles"] = artist.singles.map(release)
        } else if let album = page.album {
            message["title"] = album.title
            message["covers"] = book.covers(album.artworkURL, width: 140)
            message["artist"] = album.artist
            message["artistID"] = album.artistID ?? ""
            message["face"] = book.covers(page.face, width: 20)
            message["facts"] = album.year.map { [String($0)] } ?? []
            message["count"] = page.songs.count
        } else if let playlist = page.playlist {
            message["title"] = playlist.title
            message["covers"] = book.covers(playlist.artworkURL, width: 140)
            message["facts"] = playlist.owner.isEmpty ? [] : [playlist.owner]
            message["count"] = SearchLogic.playlistCount(playlist)
        }
        note(page)
        host.send(message)
    }

    private func rows(_ page: Page, from: Int = 0) -> [[String: Any]] {
        if let artist = page.artist {
            return zip(page.songs, artist.topSongs).map { song, track in book.row(song, line: track.plays) }
        }
        return page.songs[from...].map { book.row($0) }
    }

    /// An artist, album or playlist the window has shown; else its page is asked for.
    func thing(_ kind: String, _ id: String) async -> SearchItem? {
        if let known = book.thing(kind, id) { return known }
        guard let kind = Kind(rawValue: kind), let page = try? await page(kind, id) else { return nil }
        note(page)
        return book.thing(kind.rawValue, page.id)
    }

    /// What a page is of, for keeping it in the library.
    private func note(_ page: Page) {
        if let artist = page.artist {
            book.keep(.artist(BrowseArtist(id: page.id, name: artist.name, photoURL: artist.photoURL)))
            for release in artist.albums + artist.singles {
                book.keep(.album(SearchAlbum(release: release, artist: artist.name, artistID: page.id, isExplicit: false)))
            }
        } else if let album = page.album {
            let release = BrowseRelease(id: page.id, title: album.title, kind: album.kind, year: album.year, artworkURL: album.artworkURL)
            book.keep(.album(SearchAlbum(release: release, artist: album.artist, artistID: album.artistID, isExplicit: false)))
        } else if let playlist = page.playlist {
            book.keep(.playlist(SearchPlaylist(id: page.id, title: playlist.title, owner: playlist.owner, artworkURL: playlist.artworkURL)))
        }
    }

    private func release(_ release: BrowseRelease) -> [String: Any] {
        let year = release.year.map(String.init)
        let parts = release.kind == .album ? [year ?? release.kind.text] : [release.kind.text, year].compactMap { $0 }
        return ["id": release.id, "title": release.title, "line": parts.joined(separator: " • "), "covers": book.covers(release.artworkURL, width: 180)]
    }
}
