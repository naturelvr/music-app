import AVFoundation
import SwiftUI

@main
struct MusicApp: App {
    @State private var metrics: Metrics
    @State private var player: Player
    @State private var search: SearchModel
    @State private var history: PlayHistory
    @State private var likes = LikedSongs()
    @State private var recents = RecentSearches()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let metrics = Metrics()
        do {
            // .playback ignores the silent switch. Background audio comes in step 2.
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        } catch {
            metrics.audioSessionError = "setCategory: \(error.localizedDescription)"
        }
        _metrics = State(initialValue: metrics)
        let player = Player(resolver: YouTubeKitResolver(), metrics: metrics)
        let history = PlayHistory()
        player.history = history
        _player = State(initialValue: player)
        _history = State(initialValue: history)
        _search = State(initialValue: SearchModel(backend: YTMusicSearch(), metrics: metrics))
    }

    var body: some Scene {
        WindowGroup {
            RootView(player: player, metrics: metrics, search: search, history: history, likes: likes,
                     recents: recents)
                // The keyboard must not move or shrink anything (Search field pinned at y 70).
                .ignoresSafeArea(.keyboard)
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .background: player.appMovedToBackground()
                    case .active: player.appBecameActive()
                    default: break
                    }
                }
        }
    }
}
