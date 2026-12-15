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

    @State private var tab: AppTab = .home
    /// Bumped when the Search tab is tapped while already selected: the field takes focus.
    @State private var searchFocusRequest = 0
    /// Collapse state from the scroll rules; ignored while no song is loaded.
    @State private var collapsedByScroll = false
    @State private var showPlayer = false
    @State private var showDebug = false
    @State private var showError = false
    @AppStorage(DockStyle.nativeKey) private var nativeDock = false

    private typealias V = HomeValues

    private var hasSong: Bool { player.currentEntry != nil }
    private var collapsed: Bool { collapsedByScroll && hasSong }

    var body: some View {
        Group {
            if nativeDock { nativeTabs } else { customDock }
        }
        // Anchored top-left, never centred: if any level still shrinks for the keyboard, only the
        // bottom is lost and nothing at the top moves (Search field rose 119.5 pt on b28/b29).
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea(.keyboard)
        .preferredColorScheme(.dark)
        .onChange(of: tab) { _, _ in collapsedByScroll = false }
        .sheet(isPresented: $showDebug) { DebugView(metrics: metrics, player: player) }
        .sheet(isPresented: $showError) { PlaybackErrorSheet(player: player, isPresented: $showError) }
        .fullScreenCover(isPresented: $showPlayer) {
            NowPlayingScreen(player: player, metrics: metrics, likes: likes)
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
                     isActive: tab == .search, focusRequest: searchFocusRequest, onScroll: scrolled)
    }

    /// The profile button (long press = debug screen) lives here now (Nikola, 15 Dec).
    private var libraryScreen: some View {
        LibraryScreen(likes: likes, onScroll: scrolled, onShowDebug: { showDebug = true })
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
        .tint(V.Colours.tabSelected)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory {
            NativeMiniPlayer(player: player, onOpenPlayer: openPlayer)
        }
    }

    // MARK: Behaviour

    private func reselected(_ value: AppTab) {
        if value == .search { searchFocusRequest += 1 }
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
