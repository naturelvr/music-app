import SwiftUI
import UIKit

/// Home / Search / Library: the native iOS TabView with the mini player as its bottom accessory
/// (0.22.0, 2d).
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
    /// Home's New releases (0.34.0), until there are mixes.
    let home: HomeFeedStore
    let mixes: Mixes
    /// Import from other services (0.49.0).
    let imports: ImportModel
    let stats: Stats

    @State private var tab: AppTab = .home
    /// Bumped when the Search tab is tapped while already selected: the field takes focus.
    @State private var searchFocusRequest = 0
    /// Bumped when the Home / Library tab is tapped while its root shows: back to the top (0.34.1).
    @State private var homeTopRequest = 0
    @State private var libraryTopRequest = 0
    /// Each tab's page stack (0.18.0: artist and album pages open in the tab they came from).
    @State private var homePath: [AppRoute] = []
    @State private var searchPath: [AppRoute] = []
    @State private var libraryPath: [AppRoute] = []
    /// The first start's (0.53.0), instead of the tabs.
    @State private var firstPath: [AppRoute] = []
    /// Signing in (0.54.0), over the Welcome page.
    @State private var welcomePath: [AppRoute] = []
    @State private var forms = AccountForms()
    @State private var showPlayer = false
    @State private var showDebug = false
    /// "Give your playlist a name" sheet (0.15.0).
    @State private var showCreate = false
    @State private var createCloseRequest = 0
    /// Add sheet and playlist picker (0.16.0).
    @State private var sheets = PlaylistSheets()
    /// The one toast, over every page (0.25.0).
    @State private var toaster = Toaster()
    /// Now Playing zooms out of the mini player and back into it (0.22.0, 2d).
    @Namespace private var playerZoom

    private typealias V = HomeValues

    private var hasSong: Bool { player.currentEntry != nil }

    private var deleteAlertShown: Binding<Bool> {
        Binding(get: { sheets.deleteRequest != nil }, set: { if !$0 { sheets.deleteRequest = nil } })
    }

    var body: some View {
        base
        // Over everything, the dock included (Create sheet board: black above the sheet).
        .overlay(alignment: .topLeading) {
            if showCreate { createSheet }
            // Now Playing shows the picker itself while it is open (it covers this view).
            if let sheet = sheets.sheet, !showPlayer { playlistSheet(sheet) }
            ToastOverlay(toaster: toaster)
                .ignoresSafeArea()
                .ignoresSafeArea(.keyboard)
        }
        // Anchored top-left, never centred: if any level still shrinks for the keyboard, only the
        // bottom is lost and nothing at the top moves (Search field rose 119.5 pt on b28/b29).
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea(.keyboard)
        .preferredColorScheme(.dark)
        // System controls (sheets, the debug screen, text carets) use the app's accent too.
        .tint(AppAccent.color)
        // Now Playing's artist name and menu ask for a page (0.18.0).
        .onChange(of: sheets.pageRequestCount) { _, _ in
            guard let route = sheets.pageRequest else { return }
            if showPlayer { showPlayer = false }
            open(route)
        }
        // Lyrics are fetched when a song starts, so the lyrics view opens with them ready.
        .onChange(of: player.shownSong?.videoID, initial: true) { _, _ in lyrics.load(for: player.shownSong) }
        // Those of the next two songs, too (0.57.0); during a mix the new song is still to be shown.
        .onChange(of: songsAhead.map(\.videoID), initial: true) { _, _ in lyrics.comingUp(songsAhead) }
        .onChange(of: cover) { _, new in coverChanged(to: new) }
        .modifier(MovingCoverScout(player: player, metrics: metrics))
        .sheet(isPresented: $showDebug) {
            DebugView(metrics: metrics, player: player, playlists: playlists, recommendations: recommendations,
                      history: history)
        }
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
                             lyrics: lyrics, services: makeServices(open: { sheets.requestPage($0) }))
                // Grows out of the mini player; iOS's swipe down shrinks it back (0.22.0, 2d).
                .navigationTransition(.zoom(sourceID: PlayerZoom.sourceID, in: playerZoom))
        }
        .onAppear {
            Keyboard.watch()
            // Next main-loop turn, so the first frame has been committed.
            Task { @MainActor in
                await Task.yield()
                metrics.recordLaunch()
            }
        }
    }

    private var cover: Account.Cover { Account.shared.cover }

    /// Whose lyrics are fetched early.
    private var songsAhead: [Song] {
        (player.mixing == nil ? [] : [player.nowPlaying].compactMap(\.self)) + player.nextSongs(2)
    }

    /// The tabs, or what comes before them: signing in (0.54.0) and a new account's first start (0.53.0).
    @ViewBuilder
    private var base: some View {
        switch cover {
        case .none:
            nativeTabs
                .transition(.opacity)
                .onDisappear {
                    guard cover == .welcome || cover == .greeting else { return }
                    homePath = []
                    searchPath = []
                    libraryPath = []
                    tab = .home
                }
        case .welcome:
            PageNavigation(path: $welcomePath, root: AnyView(WelcomePage(forms: forms, onEmail: { open(.createAccount) })),
                           page: { page($0) })
                .ignoresSafeArea()
                .transition(.opacity)
                .onDisappear {
                    guard cover != .welcome else { return }
                    welcomePath = []
                    forms.clear()
                }
        case .greeting:
            GreetingPage()
                .transition(.opacity)
        case .newcomer:
            NewcomerStart { hasName in
                PageNavigation(path: $firstPath, root: hasName ? AnyView(bringMusicPage(onBack: nil))
                    : AnyView(NamePage(onNext: { open(.firstMusic) })), page: { page($0) })
            }
            .ignoresSafeArea()
            .transition(.opacity)
            .onDisappear { if cover != .newcomer { firstPath = [] } }
        }
    }

    /// Signed in or out. The pages left behind are taken away in `base`, once they have faded: on a slow phone
    /// they were seen going (0.55.0).
    private func coverChanged(to new: Account.Cover) {
        if new == .newcomer, Profile.shared.name == nil, Keyboard.isOpen {
            Keyboard.hold(.name, pageMoves: false)
        } else {
            Keyboard.close()
        }
        if new == .welcome {
            showPlayer = false
            showCreate = false
            sheets.dismissNow()
        }
    }

    /// The keyboard stays when the next page has a field, too, and goes otherwise (0.55.0).
    private func keepKeyboard(from old: AppRoute?, to new: AppRoute?) {
        guard old.flatMap(keyboard) != nil else { return }
        if let kind = new.flatMap(keyboard) { Keyboard.hold(kind, pageMoves: true) } else { Keyboard.close() }
    }

    /// The account pages open it by themselves.
    private func keyboard(of route: AppRoute) -> Keyboard.Kind? {
        switch route {
        case .createAccount, .newEmail: .email
        // The address may have come along.
        case .signIn: AccountRules.email(forms.email) == nil ? .email : .password
        case .newPassword, .changePassword, .passwordForGoogle: .password
        case .code: .code
        default: nil
        }
    }

    private func bringMusicPage(onBack: (() -> Void)?) -> BringMusicPage {
        BringMusicPage(services: services, backup: backup, onFinish: { finishFirstStart() }, onBack: onBack)
    }

    /// Over for good: Home, or the Library with what was just added.
    private func finishFirstStart(in tab: AppTab = .home) {
        metrics.recordQueueEvent("First start: done, \(tab)")
        self.tab = tab
        withAnimation(Account.fade) { Profile.shared.finishFirstStart() }
        mixes.refreshIfDue()
    }

    // MARK: Tabs

    private var homeScreen: some View {
        PageNavigation(
            path: $homePath,
            root: AnyView(HomeScreen(player: player, history: history, mixes: mixes, feed: home, services: services, onOpen: { open($0) },
                                     topRequest: homeTopRequest)),
            page: { page($0) })
        .ignoresSafeArea()
    }

    private var searchScreen: some View {
        PageNavigation(
            path: $searchPath,
            root: AnyView(SearchScreen(player: player, search: search, likes: likes, recents: recents, metrics: metrics,
                                       isActive: tab == .search, focusRequest: searchFocusRequest, services: services,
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
            root: AnyView(LibraryScreen(likes: likes, playlists: playlists, collections: collections, services: services,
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
                                        topRequest: libraryTopRequest,
                                        onCreate: { showCreate = true })),
            page: { page($0) })
        .ignoresSafeArea()
    }

    /// A pushed page, in any tab.
    private func page(_ route: AppRoute) -> AnyView {
        switch route {
        case .liked:
            AnyView(LikedSongsScreen(player: player, likes: likes, metrics: metrics, services: services,
                                     onBack: goBack))
        case let .playlist(id):
            AnyView(MyPlaylistScreen(id: id, player: player, playlists: playlists,
                                     recommendations: recommendations, metrics: metrics, services: services,
                                     onBack: goBack))
        case let .artist(ref):
            AnyView(ArtistScreen(ref: ref, services: services))
        case let .album(ref):
            AnyView(AlbumScreen(ref: ref, services: services))
        case let .ytPlaylist(ref):
            AnyView(YTPlaylistScreen(ref: ref, services: services))
        case let .mix(mix):
            AnyView(MixScreen(mix: mix, services: services))
        case let .releases(artistID):
            AnyView(ReleasesScreen(artistID: artistID, services: services))
        case let .artistAbout(artistID):
            AnyView(ArtistAboutScreen(artistID: artistID, services: services))
        case let .artistLiked(artistID, name):
            AnyView(ArtistLikedScreen(artistID: artistID, name: name, services: services))
        case .settings:
            AnyView(SettingsScreen(services: services, onOpen: { open($0) }, onBack: goBack))
        case .settingsListening:
            AnyView(ListeningScreen(services: services))
        case let .statsList(list, period):
            AnyView(StatsListScreen(list: list, period: period, services: services))
        case let .statsSong(key):
            AnyView(StatsItemScreen(kind: .song, key: key, services: services))
        case let .statsArtist(key):
            AnyView(StatsItemScreen(kind: .artist, key: key, services: services))
        case let .statsAlbum(key):
            AnyView(StatsItemScreen(kind: .album, key: key, services: services))
        case let .statsYear(year):
            AnyView(StatsYearScreen(year: year, services: services))
        case .settingsPlayback:
            AnyView(PlaybackSettingsScreen(player: player, onBack: goBack))
        case .settingsAppearance:
            AnyView(AppearanceSettingsScreen(onBack: goBack))
        case .settingsStorage:
            AnyView(StorageSettingsScreen(backup: backup, onBack: goBack))
        case .importMusic:
            AnyView(ImportScreen(imports: imports, onOpen: { open($0) }, onBack: goBack))
        case let .importGuide(service):
            AnyView(ImportGuideScreen(service: service, onBack: goBack))
        case .importFile:
            AnyView(ImportFileScreen(imports: imports, onOpen: { open($0) },
                                     onStarted: { id in
                                         // Back from the import leads to Import music, not to the file.
                                         goBack()
                                         open(.importJob(id))
                                     }, onBack: goBack))
        case .importFilePlaylists:
            AnyView(ImportFilePlaylistsScreen(imports: imports, onBack: goBack))
        case let .importJob(id):
            AnyView(ImportJobScreen(id: id, imports: imports, sheets: sheets, onOpen: { open($0) },
                                    onLibrary: {
                                        if cover == .newcomer { finishFirstStart(in: .library) }
                                        tab = .library
                                        libraryPath.removeAll()
                                    }, onBack: goBack))
        case let .importSongs(id, part):
            AnyView(ImportSongsScreen(id: id, part: part, imports: imports, sheets: sheets, onBack: goBack))
        case .firstName:
            AnyView(NamePage(onNext: { open(.firstMusic) }, onBack: goBack))
        case .firstMusic:
            AnyView(bringMusicPage(onBack: goBack))
        case .pickArtists:
            AnyView(PickArtistsPage(services: services, canSkip: cover == .newcomer,
                                    lift: cover == .newcomer ? 0 : hasSong ? WideButton.overMiniPlayer : WideButton.overBar, onBack: goBack))
        case .createAccount:
            AnyView(CreateAccountPage(forms: forms, onCode: { open(.code) }, onSignIn: {
                // The one for a new account needn't be the old one's.
                forms.password = ""
                open(.signIn)
            }, onBack: goBack))
        case .signIn:
            AnyView(SignInPage(forms: forms, onCode: { open(.code) }, onBack: goBack))
        case .code:
            AnyView(CodePage(forms: forms, onNext: { replaceLast(with: .newPassword) }, onDone: {
                // A new address: back to the account, which shows it.
                if cover == .none { goBack(2) }
            }, onBack: goBack))
        case .newPassword:
            AnyView(NewPasswordPage(forms: forms, use: .recovery, onDone: {}, onBack: goBack))
        case .account:
            AnyView(AccountScreen(services: services, forms: forms, onBack: goBack))
        case .changePassword:
            AnyView(NewPasswordPage(forms: forms, use: .change, onDone: goBack, onBack: goBack))
        case .passwordForGoogle:
            AnyView(NewPasswordPage(forms: forms, use: .disconnectGoogle, onDone: goBack, onBack: goBack))
        case .newEmail:
            AnyView(NewEmailPage(forms: forms, onCode: { open(.code) }, onBack: goBack))
        }
    }

    private var backup: Backup {
        Backup(playlists: playlists, likes: likes, collections: collections, history: history, imported: imports.history)
    }

    private var services: PageServices { makeServices(open: { open($0) }) }

    private func makeServices(open: @escaping (AppRoute) -> Void) -> PageServices {
        PageServices(player: player, metrics: metrics, likes: likes, playlists: playlists, sheets: sheets,
                     toaster: toaster, browse: browse, collections: collections, mixes: mixes, imports: imports, stats: stats, open: open,
                     back: { goBack() })
    }

    /// Pushes a page on the tab in front.
    private func open(_ route: AppRoute) {
        if cover == .welcome {
            guard welcomePath.last != route else { return }
            keepKeyboard(from: welcomePath.last, to: route)
            welcomePath.append(route)
            return
        }
        if cover == .newcomer {
            guard !route.isInFirstStart else {
                firstPath.append(route)
                return
            }
            finishFirstStart(in: .library)
            libraryPath.append(route)
            return
        }
        switch tab {
        case .home: push(route, on: &homePath)
        case .search: push(route, on: &searchPath)
        case .library: push(route, on: &libraryPath)
        }
    }

    private func push(_ route: AppRoute, on path: inout [AppRoute]) {
        keepKeyboard(from: path.last, to: route)
        path.append(route)
    }

    /// Back button of a pushed page (and a playlist page whose playlist is gone).
    private func goBack() { goBack(1) }

    /// All at once, so that it is one movement.
    private func goBack(_ pages: Int) {
        func shorten(_ path: inout [AppRoute]) {
            let shorter = Array(path.dropLast(pages))
            keepKeyboard(from: path.last, to: shorter.last)
            path = shorter
        }
        switch cover {
        case .welcome: shorten(&welcomePath)
        case .newcomer: shorten(&firstPath)
        case .greeting: break
        case .none:
            switch tab {
            case .home: shorten(&homePath)
            case .search: shorten(&searchPath)
            case .library: shorten(&libraryPath)
            }
        }
    }

    /// The code is used up: back leads to the page before it.
    private func replaceLast(with route: AppRoute) {
        guard cover == .welcome, !welcomePath.isEmpty else { return }
        keepKeyboard(from: welcomePath.last, to: route)
        welcomePath[welcomePath.count - 1] = route
    }

    // MARK: Create sheet

    /// Full screen; the panel sits at y 62. Pull down, the black area or X close it; Create
    /// makes the playlist and opens its (empty) page in Library.
    private var createSheet: some View {
        typealias C = MyPlaylistValues.Create
        let suggestion = playlists.suggestedName
        return DragSheet(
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
        case let .details(id):
            if let playlist = playlists.playlist(id) {
                CardSheetHost(height: DetailsSheet.height, restTop: DetailsSheet.restTop, sheets: sheets,
                              content: AnyView(DetailsSheet(playlist: playlist, playlists: playlists, metrics: metrics,
                                                            onClose: { sheets.requestClose() })))
                    .frame(width: V.canvasWidth, height: V.canvasHeight)
                    .ignoresSafeArea()
                    .ignoresSafeArea(.keyboard)
                    .transition(.identity)
            } else {
                deletedElsewhere
            }
        case .profile:
            CardSheetHost(height: ProfileSheet.height, restTop: ProfileSheet.restTop, sheets: sheets,
                          content: AnyView(ProfileSheet(metrics: metrics, onClose: { sheets.requestClose() })))
                .frame(width: V.canvasWidth, height: V.canvasHeight)
                .ignoresSafeArea()
                .ignoresSafeArea(.keyboard)
                .transition(.identity)
        case let .create(songs, source):
            NewPlaylistForSongsSheet(songs: songs, source: source, playlists: playlists, metrics: metrics, sheets: sheets)
                .frame(width: V.canvasWidth, height: V.canvasHeight)
                .ignoresSafeArea()
                .ignoresSafeArea(.keyboard)
                .transition(.identity)
        case let .importPick(id, place):
            ImportPickSheetHost(id: id, place: place, imports: imports, player: player, closeRequest: sheets.closeRequest,
                                onClose: { sheets.requestClose() }, onClosed: { sheets.closed() })
                .frame(width: V.canvasWidth, height: V.canvasHeight)
                .ignoresSafeArea()
                .ignoresSafeArea(.keyboard)
                .transition(.identity)
        case .ownDates:
            OwnDatesSheetHost(stats: stats, closeRequest: sheets.closeRequest,
                              onClose: { sheets.requestClose() }, onClosed: { sheets.closed() })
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
            } else {
                deletedElsewhere
            }
        }
    }

    /// The sheet's playlist was deleted on another device (0.58.0).
    private var deletedElsewhere: some View {
        Color.clear
            .allowsHitTesting(false)
            .onAppear { sheets.dismissNow() }
    }

    private func pickerSheet(songs: [Song], source: String) -> some View {
        typealias A = MyPlaylistValues.AddSheet
        return DragSheet(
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

    // MARK: Native tab bar (0.22.0)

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
            // 0.24.1: the system's search tab, so it keeps its own circle in the minimised bar (Nikola's
            // Apple Music screenshot). Needs the iOS 27 SDK: there it sits inside the full bar; built
            // with Xcode 26 it is a separate circle there too (b62).
            Tab(HomeStrings.tabSearch, systemImage: AppSymbol.search, value: AppTab.search, role: .search) { searchScreen }
        }
        .tint(AppAccent.color)
        .tabBarMinimizeBehavior(.onScrollDown)
        .miniPlayerAccessory(shown: hasSong) {
            NativeMiniPlayer(player: player, zoom: playerZoom, isCovered: showPlayer, onOpenPlayer: openPlayer)
        }
    }

    // MARK: Behaviour

    /// A tap on the tab already selected: a pushed page goes back to the tab's root (pop to root,
    /// as in iOS); on the root Home and Library scroll to the top, and Search's field takes focus.
    private func reselected(_ value: AppTab) {
        switch value {
        case .home: if homePath.isEmpty { homeTopRequest += 1 } else { homePath.removeAll() }
        case .search: if searchPath.isEmpty { searchFocusRequest += 1 } else { searchPath.removeAll() }
        case .library: if libraryPath.isEmpty { libraryTopRequest += 1 } else { libraryPath.removeAll() }
        }
    }

    /// Also when a song failed: Now Playing says why and has Retry (0.26.0).
    private func openPlayer() {
        showPlayer = true
    }
}

/// A card with a text field (Name & details, the own profile); with the keyboard up it sits on the
/// keyboard (Nikola's screenshot), sliding there with it.
private struct CardSheetHost: View {
    let height: CGFloat
    /// Its top without the keyboard.
    let restTop: CGFloat
    let sheets: PlaylistSheets
    let content: AnyView
    @State private var keyboardTop: CGFloat?
    private typealias M = MyPlaylistValues.SongMenu

    var body: some View {
        let top = keyboardTop.map { $0 - height } ?? restTop
        DragSheet(
            frame: CGRect(x: M.x, y: top, width: M.width, height: height),
            scrim: M.scrim,
            closeRequest: sheets.closeRequest,
            excluded: { _ in false },
            onClosed: { sheets.closed() },
            content: content,
            animatesFrame: true)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
                let screen = LayoutProbe.windowHeight > 0 ? LayoutProbe.windowHeight : HomeValues.canvasHeight
                keyboardTop = frame.minY < screen ? frame.minY : nil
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

/// A new account's first page: the name, or the music when Google gave the name. Decided once: the name that is
/// typed there changes nothing.
private struct NewcomerStart<Pages: View>: View {
    @State private var hasName = Profile.shared.name != nil
    @ViewBuilder let pages: (Bool) -> Pages

    var body: some View { pages(hasName) }
}
