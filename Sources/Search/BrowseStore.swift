import Foundation
import Observation

/// Loads and keeps (for this session) artist pages, albums, discography lists, artists' full top
/// songs and songs' artist / album links, so going back and forth between pages never loads a
/// page twice. 0.18.0.
@MainActor
@Observable
final class BrowseStore {
    enum Load<Value: Equatable>: Equatable {
        case loading
        case loaded(Value)
        /// User-facing message.
        case failed(String)

        var value: Value? {
            if case let .loaded(value) = self { return value }
            return nil
        }
    }

    private(set) var artists: [String: Load<ArtistPage>] = [:]
    private(set) var albums: [String: Load<AlbumPage>] = [:]
    /// An artist's full top songs (about 100), by artist id (rows keep their play counts).
    private(set) var topSongs: [String: [BrowseTrack]] = [:]
    /// Discography grids, by browse id + params.
    private(set) var releaseLists: [String: [BrowseRelease]] = [:]
    /// 0.19.0: YouTube Music playlists, by browse id (VL...). Shown after the first 100 tracks; the
    /// rest are added page by page.
    private(set) var playlists: [String: Load<PlaylistPage>] = [:]

    @ObservationIgnored private var links: [String: SongLinks] = [:]
    @ObservationIgnored private var running: Set<String> = []
    @ObservationIgnored private let metrics: Metrics

    init(metrics: Metrics) {
        self.metrics = metrics
    }

    // MARK: Artist

    func loadArtist(_ id: String, retry: Bool = false) {
        if !retry, let state = artists[id], state.value != nil || state == .loading { return }
        guard running.insert("artist " + id).inserted else { return }
        artists[id] = .loading
        Task {
            defer { running.remove("artist " + id) }
            do {
                let page = try await YTMusicBrowse.artist(id)
                artists[id] = .loaded(page)
                note("artist \(id): \(page.name), \(page.topSongs.count) top, \(page.albums.count) albums, "
                     + "\(page.singles.count) singles, \(page.related.count) related")
                if let link = page.topSongsLink { loadTopSongs(artistID: id, link: link) }
            } catch {
                artists[id] = .failed(BrowseFailure.message(error))
                note("artist \(id) failed: \(BrowseFailure.detail(error))")
            }
        }
    }

    /// Popular "Show more" and Play / Shuffle use this list when it has arrived.
    private func loadTopSongs(artistID: String, link: BrowseLink) {
        guard topSongs[artistID] == nil, running.insert("top " + artistID).inserted else { return }
        Task {
            defer { running.remove("top " + artistID) }
            do {
                let tracks = try await YTMusicBrowse.tracks(link)
                topSongs[artistID] = tracks
                note("top songs \(artistID): \(tracks.count)")
            } catch {
                note("top songs \(artistID) failed: \(BrowseFailure.detail(error))")
            }
        }
    }

    // MARK: Album

    func loadAlbum(_ id: String, retry: Bool = false) {
        if !retry, let state = albums[id], state.value != nil || state == .loading { return }
        guard running.insert("album " + id).inserted else { return }
        albums[id] = .loading
        Task {
            defer { running.remove("album " + id) }
            do {
                let album = try await YTMusicBrowse.album(id)
                albums[id] = .loaded(album)
                note("album \(id): \(album.title), \(album.tracks.count) tracks")
            } catch {
                albums[id] = .failed(BrowseFailure.message(error))
                note("album \(id) failed: \(BrowseFailure.detail(error))")
            }
        }
    }

    /// The album, loaded now if it isn't yet (menus, 0.25.0).
    func album(_ id: String) async -> Load<AlbumPage> {
        loadAlbum(id, retry: albums[id]?.value == nil)
        await finished("album " + id)
        return albums[id] ?? .failed(ArtistStrings.loadFailed)
    }

    // MARK: Playlist

    /// At most this many pages of 100 (2,000 songs).
    private static let playlistPages = 20

    func loadPlaylist(_ id: String, retry: Bool = false) {
        if !retry, let state = playlists[id], state.value != nil || state == .loading { return }
        guard running.insert("playlist " + id).inserted else { return }
        playlists[id] = .loading
        Task {
            defer { running.remove("playlist " + id) }
            do {
                var page = try await YTMusicBrowse.playlist(id)
                playlists[id] = .loaded(page)
                note("playlist \(id): \(page.title), \(page.tracks.count) of \(page.trackCount ?? 0) tracks")
                var pages = 1
                while let token = page.continuation, pages < Self.playlistPages {
                    let more = try await YTMusicBrowse.playlistMore(token)
                    page.tracks += more.tracks
                    page.continuation = more.continuation
                    pages += 1
                    playlists[id] = .loaded(page)
                }
                if pages > 1 { note("playlist \(id): \(page.tracks.count) tracks in \(pages) pages") }
            } catch {
                // A failed later page keeps what arrived.
                if playlists[id]?.value == nil { playlists[id] = .failed(BrowseFailure.message(error)) }
                note("playlist \(id) failed: \(BrowseFailure.detail(error))")
            }
        }
    }

    /// The playlist with all its songs, loaded now if it isn't yet (menus, 0.25.0).
    func playlist(_ id: String) async -> Load<PlaylistPage> {
        loadPlaylist(id, retry: playlists[id]?.value == nil)
        await finished("playlist " + id)
        return playlists[id] ?? .failed(ArtistStrings.loadFailed)
    }

    private func finished(_ key: String) async {
        while running.contains(key), !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    // MARK: Discography

    static func key(_ link: BrowseLink) -> String {
        link.browseID + "|" + (link.params ?? "")
    }

    func loadReleases(_ link: BrowseLink, defaultKind: ReleaseKind) {
        let key = Self.key(link)
        guard releaseLists[key] == nil, running.insert("releases " + key).inserted else { return }
        Task {
            defer { running.remove("releases " + key) }
            do {
                let releases = try await YTMusicBrowse.releases(link, defaultKind: defaultKind)
                releaseLists[key] = releases
                note("releases \(link.browseID): \(releases.count)")
            } catch {
                note("releases \(link.browseID) failed: \(BrowseFailure.detail(error))")
            }
        }
    }

    // MARK: Song links

    /// The artist and album of a song: from the song itself when it has them, else asked once.
    func links(for song: Song) async throws -> SongLinks {
        if song.artistID != nil, song.albumID != nil {
            return SongLinks(artistID: song.artistID, artistName: song.artist, albumID: song.albumID,
                             albumTitle: song.album)
        }
        if let known = links[song.videoID] { return known }
        let found = try await YTMusicBrowse.songLinks(videoID: song.videoID)
        links[song.videoID] = found
        note("links \(song.videoID): artist \(found.artistID ?? "none"), album \(found.albumID ?? "none")")
        return found
    }

    func note(_ line: String) {
        metrics.recordQueueEvent("Browse: " + line)
    }
}
