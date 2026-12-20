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
