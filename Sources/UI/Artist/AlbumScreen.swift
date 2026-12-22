import SwiftUI
import UIKit

/// The album, single and EP page. 0.19.0 (Phase 5 build 3): the full-width cover layout
/// (`CollectionPage`, from Nikola's video) replaces the 0.18.0 page; loading is unchanged: the album
/// id, or found from a song first. + saves it to Library.
struct AlbumScreen: View {
    let ref: AlbumRef
    let services: PageServices

    @State private var resolvedID: String?
    @State private var resolveError: String?

    private typealias A = ArtistValues
    private typealias H = HomeValues

    private var albumID: String? { ref.id ?? resolvedID }
    private var load: BrowseStore.Load<AlbumPage>? { albumID.flatMap { services.browse.albums[$0] } }
    private var album: AlbumPage? { load?.value }

    var body: some View {
        Group {
            if let album, let albumID {
                page(album, id: albumID)
            } else {
                ZStack(alignment: .topLeading) {
                    A.Colours.screen
                    PageStatus(message: failure, retry: retry)
                    PageBackButton(action: services.back)
                }
                .frame(width: H.canvasWidth, height: H.canvasHeight, alignment: .topLeading)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .ignoresSafeArea()
                .foregroundStyle(A.Colours.text)
            }
        }
        .task(id: ref) { await start() }
    }

    private func page(_ album: AlbumPage, id: String) -> some View {
        let subject = SearchAlbum(release: BrowseRelease(id: id, title: album.title, kind: album.kind, year: album.year,
                                                         artworkURL: album.artworkURL),
                                  artist: album.artist, artistID: album.artistID, isExplicit: false)
        return CollectionPage(
            title: album.title, line2: album.artist,
            onLine2: { services.open(.artist(album.artistRef(albumID: id))) },
            meta: ArtistStrings.kindYearDot(album.kind, album.year), artworkURL: album.artworkURL,
            songs: album.songs(albumID: id),
            isPlaylist: false, isSaved: services.collections.hasAlbum(id), context: album.title, services: services,
            onToggleSave: { services.toggleSaved(subject) },
            menu: PageMenu(subject: .album(subject), services: services))
    }

    // MARK: Loading

    private var failure: String? {
        if let resolveError { return resolveError }
        if case let .failed(message) = load { return message }
        return nil
    }

    private func start() async {
        if let id = albumID {
            services.browse.loadAlbum(id)
            return
        }
        guard let song = ref.song else {
            resolveError = ArtistStrings.noAlbum
            return
        }
        resolveError = nil
        do {
            let links = try await services.browse.links(for: song)
            if let id = links.albumID {
                resolvedID = id
                services.browse.loadAlbum(id)
            } else {
                resolveError = ArtistStrings.noAlbum
            }
        } catch {
            resolveError = BrowseFailure.message(error)
        }
    }

    private func retry() {
        if let id = albumID {
            services.browse.loadAlbum(id, retry: true)
        } else {
            Task { await start() }
        }
    }
}

/// 0.19.0: a YouTube Music playlist (from Search, the artist page's playlist tiles, Library). Same
/// page as the album, with covers on the rows and the find bar. + saves it to Library.
struct YTPlaylistScreen: View {
    let ref: YTPlaylistRef
    let services: PageServices

    /// 0.20.0: the Sort choice, remembered per playlist (view only).
    @AppStorage private var sortRaw: String

    private typealias A = ArtistValues
    private typealias H = HomeValues

    init(ref: YTPlaylistRef, services: PageServices) {
        self.ref = ref
        self.services = services
        _sortRaw = AppStorage(wrappedValue: PlaylistSort.custom.rawValue, PlaylistSort.storageKey(ref.id))
    }

    private var sort: PlaylistSort { PlaylistSort(rawValue: sortRaw) ?? .custom }

    private var load: BrowseStore.Load<PlaylistPage>? { services.browse.playlists[ref.id] }

    var body: some View {
        Group {
            if let playlist = load?.value {
                page(playlist)
            } else {
                ZStack(alignment: .topLeading) {
                    A.Colours.screen
                    PageStatus(message: failure, retry: { services.browse.loadPlaylist(ref.id, retry: true) })
                    PageBackButton(action: services.back)
                }
                .frame(width: H.canvasWidth, height: H.canvasHeight, alignment: .topLeading)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .ignoresSafeArea()
                .foregroundStyle(A.Colours.text)
            }
        }
        .task(id: ref) { services.browse.loadPlaylist(ref.id) }
    }

    private var failure: String? {
        if case let .failed(message) = load { return message }
        return nil
    }

    private func page(_ playlist: PlaylistPage) -> some View {
        let songs = playlist.songs(sort)
        let seconds = ArtistLogic.totalSeconds(playlist.tracks.map(\.duration))
        let count = SearchLogic.playlistCount(playlist)
        // "5.5M views • 28 songs • 1h 47m"; YouTube's own playlists have no views.
        let meta = [playlist.views, ArtistStrings.songCount(count),
                    seconds > 0 ? MyPlaylistStrings.duration(seconds: seconds) : nil]
            .compactMap { $0 }.joined(separator: " • ")
        let saved = SearchPlaylist(id: ref.id, title: playlist.title, owner: playlist.owner,
                                   artworkURL: playlist.artworkURL)
        return CollectionPage(
            title: playlist.title, line2: playlist.owner, meta: meta, artworkURL: playlist.artworkURL, songs: songs,
            isPlaylist: true, isSaved: services.collections.hasPlaylist(ref.id), context: playlist.title,
            services: services,
            onToggleSave: { services.toggleSaved(saved) },
            menu: PageMenu(subject: .ytPlaylist(saved), services: services, sort: $sortRaw))
            .onAppear {
                services.metrics.recordQueueEvent("YouTube playlist page: \(playlist.title), \(songs.count) songs")
            }
    }

}

/// Circle with a plus, in a 22 box.
struct PlusCircle: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 22
        var p = Path()
        p.addEllipse(in: rect.insetBy(dx: 1.1 * s, dy: 1.1 * s))
        p.move(to: CGPoint(x: rect.minX + 6.5 * s, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.minX + 15.5 * s, y: rect.midY))
        p.move(to: CGPoint(x: rect.midX, y: rect.minY + 6.5 * s))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.minY + 15.5 * s))
        return p
    }
}
