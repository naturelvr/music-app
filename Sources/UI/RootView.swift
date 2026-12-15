import SwiftUI

/// Home / Search / Library with the dock on every tab. The dock is the custom glass overlay,
/// or (debug switch, for the comparison screenshots) the native iOS 26 TabView.
struct RootView: View {
    let player: Player
    let metrics: Metrics
    let search: SearchModel
    let history: PlayHistory

    @State private var tab: AppTab = .home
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
        .preferredColorScheme(.dark)
        .onChange(of: tab) { _, _ in collapsedByScroll = false }
        .sheet(isPresented: $showDebug) { DebugView(metrics: metrics, player: player) }
        .sheet(isPresented: $showError) { PlaybackErrorSheet(player: player, isPresented: $showError) }
        .fullScreenCover(isPresented: $showPlayer) {
            NowPlayingScreen(player: player, metrics: metrics)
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
        ZStack {
            // All tabs stay alive (scroll positions kept); only the selected one shows.
            tabPage(.home) { homeScreen }
            tabPage(.search) {
                SearchListScreen(player: player, search: search,
                                 bottomReserve: searchReserve, onScroll: scrolled)
            }
            tabPage(.library) { PlaceholderScreen() }

            DockView(player: player, tab: $tab, collapsed: collapsed, onOpenPlayer: openPlayer)
        }
    }

    /// Room under the search list: from the dock's top to the bottom safe area (34 pt on iPhone 17).
    private var searchReserve: CGFloat {
        let top = hasSong ? V.MiniPlayer.y : V.TabBar.y
        return V.canvasHeight - top - 34
    }

    private func tabPage<Content: View>(_ value: AppTab, @ViewBuilder content: () -> Content) -> some View {
        let shown = tab == value
        return content()
            .opacity(shown ? 1 : 0)
            .allowsHitTesting(shown)
            .accessibilityHidden(!shown)
    }

    private var homeScreen: some View {
        HomeScreen(player: player, history: history, onScroll: scrolled, onShowDebug: { showDebug = true })
    }

    // MARK: Native comparison

    private var nativeTabs: some View {
        TabView(selection: $tab) {
            Tab(HomeStrings.tabHome, image: V.Icon.home, value: AppTab.home) { homeScreen }
            Tab(HomeStrings.tabSearch, image: V.Icon.search, value: AppTab.search, role: .search) {
                SearchListScreen(player: player, search: search, bottomReserve: 0, onScroll: { _, _ in })
            }
            Tab(HomeStrings.tabLibrary, image: V.Icon.library, value: AppTab.library) { PlaceholderScreen() }
        }
        .tint(V.Colours.tabSelected)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory {
            NativeMiniPlayer(player: player, onOpenPlayer: openPlayer)
        }
    }

    // MARK: Behaviour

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
