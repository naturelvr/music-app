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
            onToggleSave: { toggleSaved(album, id: id) },
            toastText: toast.text,
            songPlace: .album,
            onMore: { openMenu(album, id: id, songs: songs) })
    }

    private func toggleSaved(_ album: AlbumPage, id: String) {
        let now = services.collections.toggleAlbum(id: id, album: album)
        showToast(now ? ArtistStrings.addedToLibrary : ArtistStrings.removedFromLibrary)
    }

    /// 0.20.0: the album sheet (cover, title, artist): Share, Add to / Remove from Your Library,
    /// Add to playlist, Go to artist (Go to radio removed in 0.21.1).
    private func openMenu(_ album: AlbumPage, id: String, songs: [Song]) {
        services.sheets.openPageMenu(
            .init(artworkURL: album.artworkURL, round: false, title: album.title, subtitle: album.artist),
            items: PageMenuLogic.album(saved: services.collections.hasAlbum(id))) { item in
                switch item {
                case .share:
                    SharePresenter.share(PageMenuLogic.shareURL(albumBrowseID: id))
                case .saveToLibrary:
                    toggleSaved(album, id: id)
                case .addToPlaylist:
                    guard !songs.isEmpty else { return }
                    services.sheets.replace(with: .pick(songs: songs, source: "Album menu"))
                case .goToArtist:
                    services.open(.artist(ArtistRef(id: album.artistID, name: album.artist,
                                                    song: album.artistID == nil ? songs.first : nil)))
                default:
                    services.metrics.recordQueueEvent("Album menu: \(PageMenuText.title(item)): not built yet")
                }
            }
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
    /// 0.20.0: the Sort sheet's choice, remembered per playlist (view only).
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
        let songs = sort.apply(playlist.tracks.map { Song($0) }, title: \.title, artist: \.artist,
                               album: { $0.album ?? "" }, added: { _ in nil })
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
            onToggleSave: { toggleSaved(saved) },
            toastText: toast.text,
            songPlace: .ytPlaylist,
            popover: PageMenuText.popoverEntries(
                PageMenuLogic.ytPlaylist(saved: services.collections.hasPlaylist(ref.id)), myPlaylist: false,
                action: { menuChose($0, playlist: playlist, saved: saved, songs: songs) },
                inert: { services.metrics.recordQueueEvent("Playlist menu: \(PageMenuText.title($0)): not built yet") }))
            .onAppear {
                services.metrics.recordQueueEvent("YouTube playlist page: \(playlist.title), \(songs.count) songs")
            }
    }

    private func toggleSaved(_ saved: SearchPlaylist) {
        let now = services.collections.togglePlaylist(saved)
        showToast(now ? ArtistStrings.addedToLibrary : ArtistStrings.removedFromLibrary)
    }

    /// 0.20.0 popover: Sort, Share, Add to / Remove from Your Library, Add to Queue, Add to other
    /// playlist work; Download, Switch to video and Exclude are only logged.
    private func menuChose(_ item: PageMenuItem, playlist: PlaylistPage, saved: SearchPlaylist, songs: [Song]) {
        switch item {
        case .sort:
            services.sheets.openSort(key: PlaylistSort.storageKey(ref.id), options: PlaylistSort.options(hasAddedDates: false))
        case .share:
            SharePresenter.share(PageMenuLogic.shareURL(playlistBrowseID: ref.id))
        case .saveToLibrary:
            toggleSaved(saved)
        case .addToQueue:
            guard !songs.isEmpty else { return }
            services.player.addToQueue(songs, from: playlist.title)
            showToast(EditStrings.addedToQueue(songs.count))
        case .addToOtherPlaylist:
            services.sheets.openPicker(songs, source: "YouTube playlist menu")
        default:
            services.metrics.recordQueueEvent("Playlist menu: \(PageMenuText.title(item)): not built yet")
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
