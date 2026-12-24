import SwiftUI

extension Song {
    /// What its moving cover is looked for with. A video shows its own picture, not an album's.
    var coverSource: MovingCoverSource.Song? {
        isVideo ? nil : MovingCoverSource.Song(title: title, artist: artist, album: album)
    }
}

/// Asks for the moving covers of the playing song and the next few as soon as a song starts (0.47.0), also
/// while the player is closed. Only small answers: the videos load once the player is open.
struct MovingCoverScout: ViewModifier {
    let player: Player
    let metrics: Metrics

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(MovingCoverSettings.isOnKey) private var isOn = true

    /// Songs after the playing one.
    private static let ahead = 3
    /// Skipped songs aren't looked for.
    static let after: Duration = .milliseconds(300)

    private struct Search: Hashable {
        let entryID: UUID?
        let runs: Bool
    }

    func body(content: Content) -> some View {
        content.task(id: Search(entryID: player.currentEntry?.id, runs: isOn && !reduceMotion && scenePhase == .active)) {
            guard isOn, !reduceMotion, scenePhase == .active, player.nowPlaying != nil else { return }
            try? await Task.sleep(for: Self.after)
            await player.songComesFirst()
            guard !Task.isCancelled, !ProcessInfo.processInfo.isLowPowerModeEnabled, let song = player.nowPlaying else { return }
            for song in [song] + player.nextSongs(Self.ahead) {
                guard !Task.isCancelled else { return }
                guard let source = song.coverSource else { continue }
                if let note = await MovingCovers.shared.find(source).note { metrics.recordQueueEvent(note) }
            }
        }
    }
}
