import SwiftUI
import UIKit

/// Home / Search / Library with the dock on every tab. 0.22.0 (2d): the native iOS TabView with
/// the mini player as its bottom accessory; the old custom glass dock stays behind a debug switch
/// as a fallback.
struct RootView: View {
    let player: Player
    let metrics: Metrics
    let search: SearchModel
    let history: PlayHistory
    let likes: LikedSongs
    let recents: RecentSearches
    let playlists: Playlists
    let recommendations: PlaylistRecommendations
    let lyrics: LyricsService
    /// Artist and album pages (0.18.0).
    let browse: BrowseStore
    let collections: SavedCollections
    /// Home's YouTube Music shelves (0.21.0).
    let home: HomeFeedStore

    @State private var tab: AppTab = .home
    /// Bumped when the Search tab is tapped while already selected: the field takes focus.
    @State private var searchFocusRequest = 0
    /// Each tab's page stack (0.18.0: artist and album pages open in the tab they came from).
    @State private var homePath: [AppRoute] = []
    @State private var searchPath: [AppRoute] = []
    @State private var libraryPath: [AppRoute] = []
    /// Collapse state from the scroll rules; ignored while no song is loaded.
    @State private var collapsedByScroll = false
    @State private var showPlayer = false
    @State private var showDebug = false
    @State private var showError = false
    /// "Give your playlist a name" sheet (0.15.0).
    @State private var showCreate = false
    @State private var createCloseRequest = 0
    /// Add sheet and playlist picker (0.16.0).
    @State private var sheets = PlaylistSheets()
    @AppStorage(DockStyle.customKey) private var useCustomDock = false
    /// Now Playing zooms out of the mini player and back into it (0.22.0, 2d).
    @Namespace private var playerZoom

    private typealias V = HomeValues

    private var hasSong: Bool { player.currentEntry != nil }

    private var deleteAlertShown: Binding<Bool> {
        Binding(get: { sheets.deleteRequest != nil }, set: { if !$0 { sheets.deleteRequest = nil } })
    }
    private var collapsed: Bool { collapsedByScroll && hasSong }

    var body: some View {
        Group {
            if useCustomDock { customDock } else { nativeTabs }
        }
        // Over everything, the dock included (Create sheet board: black above the sheet).
        .overlay(alignment: .topLeading) {
            if showCreate { createSheet }
            // Now Playing shows the picker itself while it is open (it covers this view).
            if let sheet = sheets.sheet, !showPlayer { playlistSheet(sheet) }
        }
        // Anchored top-left, never centred: if any level still shrinks for the keyboard, only the
        // bottom is lost and nothing at the top moves (Search field rose 119.5 pt on b28/b29).
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea(.keyboard)
        .preferredColorScheme(.dark)
        // System controls (sheets, the debug screen, text carets) use the app's accent too.
        .tint(AppAccent.color)
        .onChange(of: tab) { _, _ in collapsedByScroll = false }
        .onChange(of: libraryPath) { _, _ in collapsedByScroll = false }
        .onChange(of: homePath) { _, _ in collapsedByScroll = false }
        .onChange(of: searchPath) { _, _ in collapsedByScroll = false }
        // Now Playing's artist name / menu and the song menus ask for a page (0.18.0).
        .onChange(of: sheets.pageRequestCount) { _, _ in
            guard let route = sheets.pageRequest else { return }
            if showPlayer { showPlayer = false }
            open(route)
        }
        // Lyrics are fetched when a song starts, so the lyrics view opens with them ready.
        .onChange(of: player.nowPlaying?.videoID, initial: true) { _, _ in lyrics.load(for: player.nowPlaying) }
        .sheet(isPresented: $showDebug) {
            DebugView(metrics: metrics, player: player, playlists: playlists, recommendations: recommendations,
                      history: history)
        }
        .sheet(isPresented: $showError) { PlaybackErrorSheet(player: player, isPresented: $showError) }
        // Delete playlist asks first (native alert; 0.20.0).
        .alert(EditStrings.deleteTitle, isPresented: deleteAlertShown, presenting: sheets.deleteRequest.flatMap { playlists.playlist($0) }) { playlist in
            Button(EditStrings.delete, role: .destructive) {
                metrics.recordQueueEvent("Playlist deleted: \(playlist.name), \(playlist.songs.count) songs")
                playlists.delete(playlist.id)
                sheets.deleteRequest = nil
            }
            Button(EditStrings.cancel, role: .cancel) { sheets.deleteRequest = nil }
        } message: { playlist in
            Text(EditStrings.deleteMessage(playlist.name))
        }
        .fullScreenCover(isPresented: $showPlayer) {
            NowPlayingScreen(player: player, metrics: metrics, likes: likes, playlists: playlists, sheets: sheets,
                             lyrics: lyrics)
                // Grows out of the mini player; iOS's swipe down shrinks it back (0.22.0, 2d).
                .navigationTransition(.zoom(sourceID: PlayerZoom.sourceID, in: playerZoom))
        }
        .onAppear {
            // Next main-loop turn, so the first frame has been committed.
            Task { @MainActor in
                await Task.yield()
                metrics.recordLaunch()
            }
        }
    }

    // MARK: Custom dock (debug fallback since 0.22.0)

    private var customDock: some View {
        ZStack(alignment: .topLeading) {
            // All tabs stay alive (scroll positions kept); only the selected one shows.
            tabPage(.home) { homeScreen }
            tabPage(.search) { searchScreen }
            tabPage(.library) { libraryScreen }

            DockView(player: player, tab: $tab, collapsed: collapsed, zoom: playerZoom, onOpenPlayer: openPlayer,
                     onReselect: reselected)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .ignoresSafeArea(.keyboard)
    }


    private func tabPage<Content: View>(_ value: AppTab, @ViewBuilder content: () -> Content) -> some View {
        let shown = tab == value
        return content()
            .opacity(shown ? 1 : 0)
            .allowsHitTesting(shown)
            .accessibilityHidden(!shown)
    }

    private var homeScreen: some View {
        PageNavigation(
            path: $homePath,
            root: AnyView(HomeScreen(player: player, feed: home, sheets: sheets, onOpen: { open($0) },
                                     onScroll: scrolled)),
            page: { page($0) })
        .ignoresSafeArea()
    }

    private var searchScreen: some View {
        PageNavigation(
            path: $searchPath,
            root: AnyView(SearchScreen(player: player, search: search, likes: likes, recents: recents, metrics: metrics,
                                       isActive: tab == .search, focusRequest: searchFocusRequest, sheets: sheets,
                                       onScroll: scrolled,
                                       collections: collections,
                                       onOpen: { open($0) })),
            page: { page($0) })
        .ignoresSafeArea()
    }

    /// The profile button (long press = debug screen) lives here now (Nikola, 15 Dec).
    /// Native navigation stack with the system bar hidden: pages draw their own back button,
    /// and the edge swipe goes back as in iOS.
    private var libraryScreen: some View {
        // 0.17.0: UIKit page stack (`PageNavigation`), so pushed pages ignore the keyboard as
        // the root does; the edge swipe still goes back as in iOS.
        PageNavigation(
            path: $libraryPath,
            root: AnyView(LibraryScreen(likes: likes, playlists: playlists, collections: collections, onScroll: scrolled,
                                        onShowDebug: { showDebug = true },
                                        onOpenSettings: { libraryPath.append(.settings) },
                                        onOpen: { item in
                                            switch item.kind {
                                            case .liked: libraryPath.append(.liked)
                                            case .playlist: if let id = item.playlistID { libraryPath.append(.playlist(id)) }
                                            case .artist:
                                                if let id = item.browseID {
                                                    libraryPath.append(.artist(ArtistRef(id: id, name: item.title)))
                                                }
                                            case .album:
                                                if let id = item.browseID {
                                                    libraryPath.append(.album(AlbumRef(id: id, title: item.title)))
                                                }
                                            case .ytPlaylist:
                                                if let id = item.browseID {
                                                    libraryPath.append(.ytPlaylist(YTPlaylistRef(id: id, title: item.title)))
                                                }
                                            }
                                        },
                                        onCreate: { showCreate = true })),
            page: { page($0) })
        .ignoresSafeArea()
    }

    /// A pushed page, in any tab.
    private func page(_ route: AppRoute) -> AnyView {
        switch route {
        case .liked:
            AnyView(LikedSongsScreen(player: player, likes: likes, metrics: metrics, sheets: sheets,
                                     onScroll: scrolled, onBack: goBack, dockCollapsed: collapsed))
        case let .playlist(id):
            AnyView(MyPlaylistScreen(id: id, player: player, playlists: playlists,
                                     recommendations: recommendations, metrics: metrics, sheets: sheets,
                                     dockCollapsed: collapsed, onScroll: scrolled, onBack: goBack))
        case let .artist(ref):
            AnyView(ArtistScreen(ref: ref, services: services))
        case let .album(ref):
            AnyView(AlbumScreen(ref: ref, services: services))
        case let .ytPlaylist(ref):
            AnyView(YTPlaylistScreen(ref: ref, services: services))
        case let .releases(artistID):
            AnyView(ReleasesScreen(artistID: artistID, services: services))
        case let .artistAbout(artistID):
            AnyView(ArtistAboutScreen(artistID: artistID, services: services))
        case let .artistLiked(artistID, name):
            AnyView(ArtistLikedScreen(artistID: artistID, name: name, services: services))
        case .settings:
            AnyView(SettingsScreen(history: history, onOpen: { open($0) }, onBack: goBack))
        case .settingsListening:
            AnyView(ListeningScreen(history: history, player: player, onOpen: { open($0) }, onBack: goBack))
        case .settingsRecent:
            AnyView(RecentlyPlayedScreen(history: history, player: player, onBack: goBack))
        case .settingsPlayback:
            AnyView(PlaybackSettingsScreen(onBack: goBack))
        case .settingsAppearance:
            AnyView(AppearanceSettingsScreen(onBack: goBack))
        case .settingsStorage:
            AnyView(StorageSettingsScreen(onBack: goBack))
        }
    }

    private var services: PageServices {
        PageServices(player: player, metrics: metrics, likes: likes, playlists: playlists, sheets: sheets,
                     browse: browse, collections: collections, open: { open($0) }, back: { goBack() },
                     dockCollapsed: collapsed, onScroll: scrolled)
    }

    /// Pushes a page on the tab in front.
    private func open(_ route: AppRoute) {
        switch tab {
        case .home: homePath.append(route)
        case .search: searchPath.append(route)
        case .library: libraryPath.append(route)
        }
    }

    /// Back button of a pushed page (and a playlist page whose playlist is gone).
    private func goBack() {
        switch tab {
        case .home: if !homePath.isEmpty { homePath.removeLast() }
        case .search: if !searchPath.isEmpty { searchPath.removeLast() }
        case .library: if !libraryPath.isEmpty { libraryPath.removeLast() }
        }
    }

    // MARK: Create sheet

    /// Full screen; the panel sits at y 62. Pull down, the black area or X close it; Create
    /// makes the playlist and opens its (empty) page in Library.
    private var createSheet: some View {
        typealias C = MyPlaylistValues.Create
        let suggestion = playlists.suggestedName
        return DragSheet(
            name: "Create playlist",
            frame: CGRect(x: 0, y: C.sheetTop, width: V.canvasWidth, height: C.sheetHeight),
            scrim: 1,
            closeRequest: createCloseRequest,
            excluded: { _ in false },
            onClosed: { showCreate = false },
            content: AnyView(CreatePlaylistSheet(
                suggestion: suggestion,
                onCreate: { typed in
                    let playlist = playlists.create(named: typed)
                    metrics.recordQueueEvent("Playlist created: \(playlist.name)")
                    createCloseRequest += 1
                    if tab != .library { tab = .library }
                    libraryPath.append(.playlist(playlist.id))
                },
                onClose: { createCloseRequest += 1 })))
            .frame(width: V.canvasWidth, height: V.canvasHeight)
            .ignoresSafeArea()
            .ignoresSafeArea(.keyboard)
            .transition(.identity)
    }

    // MARK: Add sheet and picker (0.16.0)

    @ViewBuilder
    private func playlistSheet(_ sheet: PlaylistSheets.Sheet) -> some View {
        switch sheet {
        case let .add(id):
            DragSheet(
                name: "Add to playlist",
                frame: CGRect(x: 0, y: MyPlaylistValues.AddSheet.top, width: V.canvasWidth,
                              height: MyPlaylistValues.AddSheet.height),
                scrim: MyPlaylistValues.AddSheet.scrim,
                closeRequest: sheets.closeRequest,
                excluded: { _ in false },
                onClosed: { sheets.closed() },
                content: AnyView(AddToPlaylistSheet(playlistID: id, player: player, playlists: playlists, likes: likes,
                                                    history: history, recommendations: recommendations,
                                                    metrics: metrics)))
                .frame(width: V.canvasWidth, height: V.canvasHeight)
                .ignoresSafeArea()
                .ignoresSafeArea(.keyboard)
                .transition(.identity)
        case let .pick(songs, source):
            pickerSheet(songs: songs, source: source)
        case let .songMenu(song, playlistID, context, place):
            let items = SongMenuLogic.items(for: place)
            DragSheet(
                name: "Song menu",
                frame: SongMenuCard.frame(itemCount: items.count),
                scrim: MyPlaylistValues.SongMenu.scrim,
                closeRequest: sheets.closeRequest,
                excluded: { _ in false },
                onClosed: { sheets.closed() },
                content: AnyView(SongMenuCard(song: song, items: items, isLiked: likes.isLiked(song.videoID),
                                              onSelect: { item in
                    songMenuSelected(item, song: song, playlistID: playlistID, context: context)
                })))
                .frame(width: V.canvasWidth, height: V.canvasHeight)
                .ignoresSafeArea()
                .transition(.identity)
        case let .pageMenu(header, items):
            DragSheet(
                name: "Page menu",
                frame: MenuCard.frame(itemCount: items.count),
                scrim: MyPlaylistValues.SongMenu.scrim,
                closeRequest: sheets.closeRequest,
                excluded: { _ in false },
                onClosed: { sheets.closed() },
                content: AnyView(MenuCard(artworkURL: header.artworkURL.flatMap(URL.init(string:)), round: header.round,
                                          title: header.title, subtitle: header.subtitle,
                                          rows: items.map { MenuCard.Row(title: PageMenuText.title($0),
                                                                         glyph: PageMenuText.glyph($0) ?? .line(.share)) },
                                          onSelect: { i in
                    let item = items[i]
                    sheets.requestClose()
                    if item.isBuilt {
                        sheets.pageMenuHandler?(item)
                    } else {
                        metrics.recordQueueEvent("Page menu: \(PageMenuText.title(item)): not built yet")
                    }
                })))
                .frame(width: V.canvasWidth, height: V.canvasHeight)
                .ignoresSafeArea()
                .transition(.identity)
        case let .sort(key, options):
            let current = PlaylistSort(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .custom
            DragSheet(
                name: "Sort",
                frame: SortSheet.frame(count: options.count),
                scrim: MyPlaylistValues.SongMenu.scrim,
                closeRequest: sheets.closeRequest,
                excluded: { _ in false },
                onClosed: { sheets.closed() },
                content: AnyView(SortSheet(options: options, current: current, onPick: { sort in
                    UserDefaults.standard.set(sort.rawValue, forKey: key)
                    metrics.recordQueueEvent("Sort: \(sort.rawValue) (\(key))")
                    sheets.requestClose()
                }, onCancel: { sheets.requestClose() })))
                .frame(width: V.canvasWidth, height: V.canvasHeight)
                .ignoresSafeArea()
                .transition(.identity)
        case let .details(id):
            if let playlist = playlists.playlist(id) {
                DetailsSheetHost(playlist: playlist, playlists: playlists, metrics: metrics, sheets: sheets)
                    .frame(width: V.canvasWidth, height: V.canvasHeight)
                    .ignoresSafeArea()
                    .ignoresSafeArea(.keyboard)
                    .transition(.identity)
            }
        case let .create(songs, source):
            NewPlaylistForSongsSheet(songs: songs, source: source, playlists: playlists, metrics: metrics, sheets: sheets)
                .frame(width: V.canvasWidth, height: V.canvasHeight)
                .ignoresSafeArea()
                .ignoresSafeArea(.keyboard)
                .transition(.identity)
        case let .edit(id):
            if let playlist = playlists.playlist(id) {
                EditSheetHost(playlist: playlist, playlists: playlists, metrics: metrics, closeRequest: sheets.closeRequest,
                              onClose: { sheets.requestClose() }, onClosed: { sheets.closed() })
                    .frame(width: V.canvasWidth, height: V.canvasHeight)
                    .ignoresSafeArea()
                    .ignoresSafeArea(.keyboard)
                    .transition(.identity)
            }
        }
    }

    private func pickerSheet(songs: [Song], source: String) -> some View {
        typealias A = MyPlaylistValues.AddSheet
        return DragSheet(
            name: "Playlist picker",
            frame: CGRect(x: 0, y: A.top, width: V.canvasWidth, height: A.height),
            scrim: MyPlaylistValues.Picker.scrim,
            closeRequest: sheets.closeRequest,
            excluded: { _ in false },
            onClosed: { sheets.closed() },
            content: AnyView(PlaylistPickerSheet(songs: songs, source: source, playlists: playlists, likes: likes,
                                                 metrics: metrics, onClose: { sheets.requestClose() },
                                                 onNewPlaylist: {
                                                     sheets.replace(with: .create(songs: songs, source: source))
                                                 })))
            .frame(width: V.canvasWidth, height: V.canvasHeight)
            .ignoresSafeArea()
            .transition(.identity)
    }

    /// Song menu choices (SongMenu board). Inert items close the card and are logged.
    private func songMenuSelected(_ item: SongMenuItem, song: Song, playlistID: UUID?, context: String) {
        switch item {
        case .addToPlaylist:
            sheets.replace(with: .pick(songs: [song], source: "Song menu"))
        case .removeFromPlaylist:
            if let playlistID {
                let removed = playlists.remove(song.videoID, from: playlistID)
                metrics.recordQueueEvent("Playlist: \(removed ? "removed" : "did not have") \(song.videoID) (song menu)")
            }
            sheets.requestClose()
        case .addToQueue:
            player.addToQueue([song], from: context)
            sheets.requestClose()
        case .goToQueue:
            guard player.currentEntry != nil else {
                metrics.recordQueueEvent("Song menu: Go to Queue: nothing playing")
                sheets.requestClose()
                return
            }
            sheets.dismissNow()
            sheets.requestQueue()
            openPlayer()
        case .goToArtist:
            sheets.requestClose()
            sheets.requestPage(.artist(ArtistRef(id: song.artistID, name: song.artist, song: song)))
        case .goToAlbum:
            sheets.requestClose()
            sheets.requestPage(.album(AlbumRef(id: song.albumID, title: song.album ?? "", song: song)))
        case .addToLiked:
            let wasLiked = likes.isLiked(song.videoID)
            likes.toggle(song)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            metrics.recordQueueEvent("Song menu: \(wasLiked ? "unliked" : "liked") \(song.videoID)")
            sheets.requestClose()
        case .share, .exclude, .hideInAlbum, .hideInPlaylist:
            metrics.recordQueueEvent("Song menu: \(SongMenuCard.title(item)): not built yet")
            sheets.requestClose()
        }
    }

    // MARK: Native tab bar (default since 0.22.0)

    private var nativeTabs: some View {
        // Proxy binding: a set to the tab already selected counts as a re-tap (not guaranteed
        // to be called by the system TabView).
        let selection = Binding<AppTab>(
            get: { tab },
            set: { value in if value == tab { reselected(value) } else { tab = value } }
        )
        return TabView(selection: selection) {
            Tab(HomeStrings.tabHome, image: V.Icon.home, value: AppTab.home) { homeScreen }
            Tab(HomeStrings.tabLibrary, image: V.Icon.library, value: AppTab.library) { libraryScreen }
            // 0.22.1: a normal tab inside the bar, as in Apple Music (2d); the `.search` role drew it as
            // a separate circle (b62).
            Tab(HomeStrings.tabSearch, image: V.Icon.search, value: AppTab.search) { searchScreen }
        }
        .tint(AppAccent.color)
        .tabBarMinimizeBehavior(.onScrollDown)
        .miniPlayerAccessory(shown: hasSong) {
            NativeMiniPlayer(player: player, zoom: playerZoom, onOpenPlayer: openPlayer)
        }
    }

    // MARK: Behaviour

    /// A tap on the tab already selected: a pushed page goes back to the tab's root (pop to root,
    /// as in iOS); on Search's root the field takes focus.
    private func reselected(_ value: AppTab) {
        switch value {
        case .home: if !homePath.isEmpty { homePath.removeAll() }
        case .search: if searchPath.isEmpty { searchFocusRequest += 1 } else { searchPath.removeAll() }
        case .library: if !libraryPath.isEmpty { libraryPath.removeAll() }
        }
    }

    /// Mockup rules: down by more than 3 pt since the last scroll event collapses, up by more
    /// than 3 pt expands, offset under 8 pt is always expanded. No song: never collapses.
    private func scrolled(old: CGFloat, new: CGFloat) {
        guard hasSong else {
            if collapsedByScroll { collapsedByScroll = false }
            return
        }
        let delta = new - old
        var next = collapsedByScroll
        if new < V.Collapse.topOffset {
            next = false
        } else if delta > V.Collapse.downThreshold {
            next = true
        } else if delta < -V.Collapse.upThreshold {
            next = false
        }
        if next != collapsedByScroll { collapsedByScroll = next }
    }

    /// Nikola: when playback failed, the bar opens the error sheet (Retry) instead.
    private func openPlayer() {
        if player.state == .failed { showError = true } else { showPlayer = true }
    }
}

/// Name & details in its card; with the keyboard up the card sits on the keyboard (Nikola's
/// screenshot), sliding there with it.
private struct DetailsSheetHost: View {
    let playlist: Playlist
    let playlists: Playlists
    let metrics: Metrics
    let sheets: PlaylistSheets
    @State private var keyboardTop: CGFloat?
    private typealias M = MyPlaylistValues.SongMenu

    var body: some View {
        let top = keyboardTop.map { $0 - DetailsSheet.height } ?? DetailsSheet.restTop
        DragSheet(
            name: "Name & details",
            frame: CGRect(x: M.x, y: top, width: M.width, height: DetailsSheet.height),
            scrim: M.scrim,
            closeRequest: sheets.closeRequest,
            excluded: { _ in false },
            onClosed: { sheets.closed() },
            content: AnyView(DetailsSheet(playlist: playlist, playlists: playlists, metrics: metrics,
                                          onClose: { sheets.requestClose() },
                                          onDelete: {
                                              sheets.requestClose()
                                              sheets.requestDelete(playlist.id)
                                          })),
            animatesFrame: true)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
                let height = LayoutProbe.windowHeight > 0 ? LayoutProbe.windowHeight : HomeValues.canvasHeight
                keyboardTop = frame.minY < height ? frame.minY : nil
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                keyboardTop = nil
            }
    }
}

/// Edit playlist: full screen under the status bar, sliding up over a 50% black; no pull to close
/// (changes would be lost), only Cancel and Save.
private struct EditSheetHost: View {
    let playlist: Playlist
    let playlists: Playlists
    let metrics: Metrics
    let closeRequest: Int
    let onClose: () -> Void
    let onClosed: () -> Void
    @State private var shown = false
    private typealias E = EditSheetValues

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(shown ? E.scrim : 0)
                .frame(width: HomeValues.canvasWidth, height: HomeValues.canvasHeight)
                .contentShape(.rect)
                .onTapGesture {}
            PlaylistEditSheet(playlist: playlist, playlists: playlists, metrics: metrics, onClose: onClose)
                .offset(y: shown ? E.top : HomeValues.canvasHeight)
        }
        .frame(width: HomeValues.canvasWidth, height: HomeValues.canvasHeight, alignment: .topLeading)
        .onAppear {
            withAnimation(.spring(duration: 0.42, bounce: 0)) { shown = true }
        }
        .onChange(of: closeRequest) { _, _ in
            withAnimation(.spring(duration: 0.38, bounce: 0)) { shown = false } completion: { onClosed() }
        }
    }
}
