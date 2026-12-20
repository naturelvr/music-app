import SwiftUI

/// Home / Search / Library with the dock on every tab. The dock is the custom glass overlay,
/// or (debug switch, for the comparison screenshots) the native iOS 26 TabView.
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

    @State private var tab: AppTab = .home
    /// Bumped when the Search tab is tapped while already selected: the field takes focus.
    @State private var searchFocusRequest = 0
    /// Library's navigation stack (Liked songs page; playlists in Phase 4).
    @State private var libraryPath: [LibraryRoute] = []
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
    @AppStorage(DockStyle.nativeKey) private var nativeDock = false

    private typealias V = HomeValues

    private var hasSong: Bool { player.currentEntry != nil }
    private var collapsed: Bool { collapsedByScroll && hasSong }

    var body: some View {
        Group {
            if nativeDock { nativeTabs } else { customDock }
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
        // Lyrics are fetched when a song starts, so the lyrics view opens with them ready.
        .onChange(of: player.nowPlaying?.videoID, initial: true) { _, _ in lyrics.load(for: player.nowPlaying) }
        .sheet(isPresented: $showDebug) {
            DebugView(metrics: metrics, player: player, playlists: playlists, recommendations: recommendations)
        }
        .sheet(isPresented: $showError) { PlaybackErrorSheet(player: player, isPresented: $showError) }
        .fullScreenCover(isPresented: $showPlayer) {
            NowPlayingScreen(player: player, metrics: metrics, likes: likes, playlists: playlists, sheets: sheets,
                             lyrics: lyrics)
                .presentationBackground(.clear) // the screen below shows while swiping down
        }
        .onAppear {
            // Next main-loop turn, so the first frame has been committed.
            Task { @MainActor in
                await Task.yield()
                metrics.recordLaunch()
            }
        }
    }

    // MARK: Custom dock (default)

    private var customDock: some View {
        ZStack(alignment: .topLeading) {
            // All tabs stay alive (scroll positions kept); only the selected one shows.
            tabPage(.home) { homeScreen }
            tabPage(.search) { searchScreen }
            tabPage(.library) { libraryScreen }

            DockView(player: player, tab: $tab, collapsed: collapsed, onOpenPlayer: openPlayer,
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
        HomeScreen(player: player, history: history, onScroll: scrolled)
    }

    private var searchScreen: some View {
        SearchScreen(player: player, search: search, likes: likes, recents: recents, metrics: metrics,
                     isActive: tab == .search, focusRequest: searchFocusRequest, sheets: sheets, onScroll: scrolled)
    }

    /// The profile button (long press = debug screen) lives here now (Nikola, 15 Dec).
    /// Native navigation stack with the system bar hidden: pages draw their own back button,
    /// and the edge swipe goes back as in iOS.
    private var libraryScreen: some View {
        // 0.17.0: UIKit page stack (`LibraryNavigation`), so pushed pages ignore the keyboard as
        // the root does; the edge swipe still goes back as in iOS.
        LibraryNavigation(
            path: $libraryPath,
            root: AnyView(LibraryScreen(likes: likes, playlists: playlists, onScroll: scrolled,
                                        onShowDebug: { showDebug = true },
                                        onOpen: { item in
                                            switch item.kind {
                                            case .liked: libraryPath.append(.liked)
                                            case .playlist: if let id = item.playlistID { libraryPath.append(.playlist(id)) }
                                            }
                                        },
                                        onCreate: { showCreate = true })),
            page: { route in
                switch route {
                case .liked:
                    AnyView(LikedSongsScreen(player: player, likes: likes, metrics: metrics, sheets: sheets,
                                             onScroll: scrolled, onBack: goBack))
                case let .playlist(id):
                    AnyView(MyPlaylistScreen(id: id, player: player, playlists: playlists,
                                             recommendations: recommendations, metrics: metrics, sheets: sheets,
                                             dockCollapsed: collapsed, onScroll: scrolled, onBack: goBack))
                }
            })
        .ignoresSafeArea()
    }

    /// Back button of a Library page (and a playlist page whose playlist is gone).
    private func goBack() {
        if !libraryPath.isEmpty { libraryPath.removeLast() }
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
        case let .songMenu(song, playlistID, context):
            let items = SongMenuLogic.items(onMyPlaylist: playlistID != nil)
            DragSheet(
                name: "Song menu",
                frame: SongMenuCard.frame(itemCount: items.count),
                scrim: MyPlaylistValues.SongMenu.scrim,
                closeRequest: sheets.closeRequest,
                excluded: { _ in false },
                onClosed: { sheets.closed() },
                content: AnyView(SongMenuCard(song: song, items: items, onSelect: { item in
                    songMenuSelected(item, song: song, playlistID: playlistID, context: context)
                })))
                .frame(width: V.canvasWidth, height: V.canvasHeight)
                .ignoresSafeArea()
                .transition(.identity)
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
                                                 metrics: metrics, onClose: { sheets.requestClose() })))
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
        case .share, .exclude, .goToRadio:
            metrics.recordQueueEvent("Song menu: \(SongMenuCard.title(item)): not built yet")
            sheets.requestClose()
        }
    }

    // MARK: Native comparison

    private var nativeTabs: some View {
        // Proxy binding: a set to the tab already selected counts as a re-tap (not guaranteed
        // to be called by the system TabView; comparison dock only).
        let selection = Binding<AppTab>(
            get: { tab },
            set: { value in if value == tab { reselected(value) } else { tab = value } }
        )
        return TabView(selection: selection) {
            Tab(HomeStrings.tabHome, image: V.Icon.home, value: AppTab.home) { homeScreen }
            Tab(HomeStrings.tabSearch, image: V.Icon.search, value: AppTab.search, role: .search) {
                searchScreen
            }
            Tab(HomeStrings.tabLibrary, image: V.Icon.library, value: AppTab.library) { libraryScreen }
        }
        .tint(AppAccent.color)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory {
            NativeMiniPlayer(player: player, onOpenPlayer: openPlayer)
        }
    }

    // MARK: Behaviour

    /// A tap on the tab already selected: Search focuses its field; Library goes back to its
    /// root page (pop to root, as in iOS).
    private func reselected(_ value: AppTab) {
        switch value {
        case .search: searchFocusRequest += 1
        case .library: if !libraryPath.isEmpty { libraryPath.removeAll() }
        default: break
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

/// Pages pushed inside the Library tab.
enum LibraryRoute: Hashable {
    case liked
    /// One of my playlists (0.15.0).
    case playlist(UUID)
}
