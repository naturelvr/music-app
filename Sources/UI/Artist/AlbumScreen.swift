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
    @State private var toast = ToastTimer()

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
        let songs = album.tracks.map { track -> Song in
            var track = track
            // Album rows carry no artist: the album's (shown under each title, as in the video).
            if track.artist.isEmpty { track.artist = album.artist }
            if track.artistID == nil { track.artistID = album.artistID }
            if track.album == nil { track.album = album.title }
            if track.albumID == nil { track.albumID = id }
            return Song(track, cover: album.artworkURL)
        }
        return CollectionPage(
            title: album.title, line2: album.artist,
            onLine2: {
                services.open(.artist(ArtistRef(id: album.artistID, name: album.artist,
                                                song: album.artistID == nil ? songs.first : nil)))
            },
            meta: ArtistStrings.kindYearDot(album.kind, album.year), artworkURL: album.artworkURL, songs: songs,
            isPlaylist: false, isSaved: services.collections.hasAlbum(id), context: album.title, services: services,
            onToggleSave: {
                let now = services.collections.toggleAlbum(id: id, album: album)
                showToast(now ? ArtistStrings.addedToLibrary : ArtistStrings.removedFromLibrary)
            },
            toastText: toast.text)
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

    private func showToast(_ text: String) {
        let id = toast.show(text)
        Task {
            try? await Task.sleep(for: A.Toast.duration)
            toast.hide(ifStill: id)
        }
    }
}

/// 0.19.0: a YouTube Music playlist (from Search, the artist page's playlist tiles, Library). Same
/// page as the album, with covers on the rows and the find bar. + saves it to Library.
struct YTPlaylistScreen: View {
    let ref: YTPlaylistRef
    let services: PageServices

    @State private var toast = ToastTimer()

    private typealias A = ArtistValues
    private typealias H = HomeValues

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
        let songs = playlist.tracks.map { Song($0) }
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
            onToggleSave: {
                let now = services.collections.togglePlaylist(saved)
                showToast(now ? ArtistStrings.addedToLibrary : ArtistStrings.removedFromLibrary)
            },
            toastText: toast.text)
            .onAppear {
                services.metrics.recordQueueEvent("YouTube playlist page: \(playlist.title), \(songs.count) songs")
            }
    }

    private func showToast(_ text: String) {
        let id = toast.show(text)
        Task {
            try? await Task.sleep(for: A.Toast.duration)
            toast.hide(ifStill: id)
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
