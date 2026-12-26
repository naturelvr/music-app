import AVFoundation
import Observation
import SwiftUI
import UIKit

/// UIKit app lifecycle (0.11.4). Until 0.11.3 this was a SwiftUI `App` with a `WindowGroup`.
/// Its root hosting controller placed the whole screen inside the keyboard-reduced safe area,
/// centred: with the keyboard open every page sat 119.5 pt too high, and no SwiftUI
/// `.ignoresSafeArea` could reach that level. Now the window's root is our own
/// `RootHostingController`, whose safe area never includes the keyboard.
@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        QueueTest.start()
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

/// The app's long-lived objects (were `@State` in the SwiftUI `App`).
@MainActor
final class AppModel {
    static let shared = AppModel()

    let metrics: Metrics
    let player: Player
    /// The same queue on all of the person's devices (0.59.0).
    let devices: Devices
    let search: SearchModel
    let history: PlayHistory
    let likes = LikedSongs()
    let recents = RecentSearches()
    /// My playlists (0.15.0) and their "Recommended songs".
    let playlists = Playlists()
    /// Followed artists and saved albums (0.18.0).
    let collections = SavedCollections()
    /// Artist and album pages, loaded once per session (0.18.0).
    private(set) lazy var browse = BrowseStore(metrics: metrics, collections: collections)
    /// Home's New releases, until there are mixes.
    private(set) lazy var home = HomeFeedStore(metrics: metrics)
    /// Home's mixes (0.45.0).
    private(set) lazy var mixes = Mixes(radio: YTMusicRadio(), history: history, likes: likes, collections: collections,
                                        playlists: playlists, metrics: metrics)
    /// Import from other services (0.49.0).
    private(set) lazy var imports = ImportModel(playlists: playlists, likes: likes, metrics: metrics)
    /// Settings > Your listening (0.51.0).
    private(set) lazy var stats = Stats(history: history, likes: likes, imported: { AppModel.shared.imports.history })
    /// Lyrics of the song playing (0.17.0).
    private(set) lazy var lyrics = LyricsService(metrics: metrics)
    private(set) lazy var recommendations = PlaylistRecommendations(
        radio: YTMusicRadio(), history: history, likes: likes, playlists: playlists, metrics: metrics)
    /// Saves the library to the account (0.54.0).
    private(set) lazy var keeper = LibraryKeeper(
        backup: Backup(playlists: playlists, likes: likes, collections: collections, history: history, imported: imports.history),
        recents: recents,
        devices: devices,
        metrics: metrics)
    /// Scene phase from the scene delegate, handed to SwiftUI's `scenePhase` environment
    /// (that environment value only updates by itself under the SwiftUI app lifecycle).
    let phase = ScenePhaseBox()

    private init() {
        let metrics = Metrics()
        do {
            // .playback ignores the silent switch. Background audio comes in step 2.
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        } catch {
            metrics.audioSessionError = "setCategory: \(error.localizedDescription)"
        }
        self.metrics = metrics
        let player = Player(resolver: YouTubeKitResolver(), metrics: metrics)
        let history = PlayHistory()
        player.history = history
        LinksAhead.shared.player = player
        devices = Devices(player: player) { metrics.recordQueueEvent($0) }
        player.devices = devices
        self.player = player
        self.history = history
        search = SearchModel(catalog: YTMusicSearch(), metrics: metrics)
        collections.onChange = {
            AppModel.shared.browse.keepSaved()
            AppModel.shared.keeper.changed(.collections)
        }
        likes.onChange = { AppModel.shared.keeper.changed(.liked) }
        playlists.onChange = { AppModel.shared.keeper.changed(.playlists) }
        history.onChange = { AppModel.shared.keeper.changed(.history, .plays) }
        imports.history.onChange = { AppModel.shared.keeper.changed(.imported) }
        recents.onChange = { AppModel.shared.keeper.changed(.searches) }
        Profile.shared.onChange = { AppModel.shared.keeper.changed(.profile) }
        player.taste = AutoplayTaste(history: history, likes: likes, imported: { AppModel.shared.imports.history })
        decideFirstStart()
    }

    /// The first start (0.53.0): only on a phone with nothing in Vela.
    private func decideFirstStart() {
        Profile.shared.decideFirstStart(
            isLoaded: playlists.isLoaded && likes.isLoaded && collections.isLoaded && history.isLoaded,
            isEmpty: playlists.all.isEmpty && likes.isEmpty && history.entries.isEmpty
                && collections.artists.isEmpty && collections.albums.isEmpty && collections.playlists.isEmpty)
    }

    /// Files that couldn't be opened at launch (0.42.0, `SafeFile`).
    func loadWaitingFiles() {
        likes.loadIfWaiting()
        history.loadIfWaiting()
        playlists.loadIfWaiting()
        collections.loadIfWaiting()
        recents.loadIfWaiting()
        guard !Profile.shared.isFirstStart else { return }
        Profile.shared.loadIfWaiting()
        decideFirstStart()
    }

    /// Signed out (0.54.0): everything of this person's leaves the phone. Songs kept in the cache are nobody's.
    func removeEverything() async {
        player.removeEverything()
        await imports.removeAll()
        likes.removeAll()
        playlists.clearAll()
        collections.removeAll()
        recents.removeAll()
        // Else the next one sees what was searched, and not their own recent searches (0.55.0).
        search.query = ""
        await history.removeAll()
        mixes.removeAll()
        stats.removeAll()
        Profile.shared.removeAll()
        BackupSettings.removeAll()
        WeeklyBackup.shared.turnOff()
        UserDefaults.standard.removeObject(forKey: Backup.lastExportKey)
        await SavedPages.shared.removeAll(except: [])
        metrics.recordQueueEvent("Signed out: the library left the phone")
    }

    /// The weekly backup (0.44.0), a little after the app was opened, when the start is done.
    func backUpLater() {
        guard WeeklyBackup.shared.isOn else { return }
        Task {
            try? await Task.sleep(for: .seconds(5))
            guard phase.value == .active else { return }
            WeeklyBackup.shared.runIfDue(Backup(playlists: playlists, likes: likes, collections: collections, history: history,
                                               imported: imports.history))
        }
    }

    /// Debug report: what each file did at launch.
    var filesLine: String {
        "Files at launch: liked \(likes.loadNote); history \(history.loadNote); playlists \(playlists.loadNote); "
            + "Library \(collections.loadNote); recent searches \(recents.loadNote); profile \(Profile.shared.loadNote); account \(Account.shared.loadNote), saved \(keeper.loadNote); weekly backup \(WeeklyBackup.shared.isOn ? WeeklyBackup.shared.note : "off")"
    }
}

@MainActor
@Observable
final class ScenePhaseBox {
    var value: ScenePhase = .active
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = RootHostingController(rootView: AppRoot(model: .shared))
        window.addGestureRecognizer(TouchWatcher.make())
        window.makeKeyAndVisible()
        self.window = window
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        AppModel.shared.phase.value = .active
        AppModel.shared.loadWaitingFiles()
        Account.shared.appBecameActive()
        AppModel.shared.keeper.appBecameActive()
        AppModel.shared.browse.keepSaved()
        AppModel.shared.backUpLater()
        AppModel.shared.player.appBecameActive()
        AppModel.shared.imports.appBecameActive()
        AppModel.shared.mixes.refreshIfDue()
        // New releases are only there until the first mixes are (0.45.0).
        if AppModel.shared.mixes.all.isEmpty { AppModel.shared.home.refreshIfStale() }
    }

    func sceneWillResignActive(_ scene: UIScene) {
        AppModel.shared.phase.value = .inactive
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        AppModel.shared.phase.value = .background
        AppModel.shared.player.appMovedToBackground()
        AppModel.shared.imports.appMovedToBackground()
        AppModel.shared.keeper.appMovedToBackground()
    }
}

/// The SwiftUI root: the app's screens, with the real scene phase in the environment.
struct AppRoot: View {
    let model: AppModel

    var body: some View {
        RootView(player: model.player, metrics: model.metrics, search: model.search, history: model.history,
                 likes: model.likes, recents: model.recents, playlists: model.playlists,
                 recommendations: model.recommendations, lyrics: model.lyrics, browse: model.browse,
                 collections: model.collections, home: model.home, mixes: model.mixes, imports: model.imports,
                 stats: model.stats)
            .environment(\.scenePhase, model.phase.value)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea()
    }
}

/// The window's root. Its safe area never contains the keyboard (`safeAreaRegions` without
/// `.keyboard`), so opening the keyboard changes no layout; the Search list makes room for the
/// keyboard itself (bottom padding = keyboard height). The view always fills the window.
final class RootHostingController: UIHostingController<AppRoot> {
    override init(rootView: AppRoot) {
        super.init(rootView: rootView)
        safeAreaRegions = .container
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if let window = view.window, view.frame != window.bounds {
            view.frame = window.bounds
        }
        LayoutProbe.hostFrame = view.frame
        LayoutProbe.windowHeight = view.window?.bounds.height ?? 0
    }
}

/// Debug: the root hosting view's frame and the window height, for the Search field line.
@MainActor
enum LayoutProbe {
    static var hostFrame: CGRect = .zero
    static var windowHeight: CGFloat = 0
}
