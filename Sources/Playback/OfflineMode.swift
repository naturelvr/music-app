import Foundation
import Network
import Observation
import SwiftUI

/// No internet for 5 seconds (0.43.0): only the songs saved on the phone can play. The lists dim the
/// others, and the queue goes past them. Shorter gaps change nothing (Nikola, 23 Dec).
@MainActor
@Observable
final class OfflineMode {
    static let shared = OfflineMode()

    /// The songs on the phone while it is offline; nil with internet.
    private(set) var playable: Set<String>?
    var isOn: Bool { playable != nil }

    /// After `playable` changed: the player's queue.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var isFirstAnswer = true

    private static let wait: Duration = .seconds(5)

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let isOnline = path.status == .satisfied
            MainActor.assumeIsolated { self?.pathChanged(isOnline: isOnline) }
        }
        monitor.start(queue: .main)
    }

    func canPlay(_ videoID: String) -> Bool {
        playable?.contains(videoID) ?? true
    }

    /// Of a song's cover and text (not its dots). The song in the player stays bright.
    func opacity(_ videoID: String, isCurrent: Bool = false) -> Double {
        isCurrent || canPlay(videoID) ? 1 : 0.35
    }

    /// A row's tap: nothing happens on a dimmed song.
    func tap(_ videoID: String, _ play: () -> Void) {
        if canPlay(videoID) { play() }
    }

    /// It couldn't be played from the phone after all (a damaged file), or the saved songs were cleared.
    func savedSongsChanged() {
        guard isOn else { return }
        waiting?.cancel()
        waiting = Task { await turnOn() }
    }

    private func pathChanged(isOnline: Bool) {
        // Opened without internet: at once.
        let delay = isFirstAnswer ? Duration.zero : Self.wait
        isFirstAnswer = false
        guard !isOnline else {
            waiting?.cancel()
            waiting = nil
            if isOn { set(nil) }
            return
        }
        guard !isOn, waiting == nil else { return }
        waiting = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await turnOn()
        }
    }

    private func turnOn() async {
        let saved = await SavedSongs.shared.all()
        guard !Task.isCancelled else { return }
        waiting = nil
        if playable != saved { set(saved) }
    }

    private func set(_ songs: Set<String>?) {
        withAnimation(.easeInOut(duration: 0.3)) { playable = songs }
        onChange?()
    }
}
