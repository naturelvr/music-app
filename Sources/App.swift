import AVFoundation
import SwiftUI

@main
struct MusicApp: App {
    @State private var metrics: Metrics
    @State private var player: Player
    @State private var search: SearchModel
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
        _player = State(initialValue: Player(resolver: YouTubeKitResolver(), metrics: metrics))
        _search = State(initialValue: SearchModel(backend: YTMusicSearch(), metrics: metrics))
    }

    var body: some Scene {
        WindowGroup {
            ContentView(player: player, metrics: metrics, search: search)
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
