import AVFoundation
import Observation

/// Listening to a version before picking it (Import, 0.49.0). The queue isn't touched: the song that plays is
/// paused meanwhile and goes on when the sheet closes.
@MainActor
@Observable
final class SongPreview {
    /// The version that plays or is loading.
    private(set) var videoID: String?
    private(set) var isLoading = false

    @ObservationIgnored private let queue: Player
    /// Made when the first version is played.
    @ObservationIgnored private var output: AVPlayer?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var pausedQueue = false

    init(queue: Player) {
        self.queue = queue
    }

    func tap(_ song: Song) {
        guard videoID != song.videoID else { return stop() }
        stop()
        videoID = song.videoID
        isLoading = true
        if queue.shownState == .playing || queue.shownState == .buffering {
            queue.togglePause()
            pausedQueue = true
        }
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let item = try await self.queue.previewItem(for: song)
                try Task.checkCancellation()
                try AVAudioSession.sharedInstance().setActive(true)
                let output = self.output ?? AVPlayer()
                output.allowsExternalPlayback = false
                self.output = output
                output.replaceCurrentItem(with: item)
                output.play()
                self.isLoading = false
                for await _ in NotificationCenter.default.notifications(named: AVPlayerItem.didPlayToEndTimeNotification, object: item).map({ _ in () }) {
                    self.stop()
                }
            } catch {
                if !Task.isCancelled { self.stop() }
            }
        }
    }

    /// The person started the queue again (lock screen, headphones).
    func queueStarted() {
        guard videoID != nil || pausedQueue else { return }
        pausedQueue = false
        stop()
    }

    /// The sheet closes: the song from before goes on.
    func close() {
        stop()
        if pausedQueue, queue.shownState == .paused { queue.togglePause() }
        pausedQueue = false
    }

    private func stop() {
        task?.cancel()
        task = nil
        output?.pause()
        output?.replaceCurrentItem(with: nil)
        videoID = nil
        isLoading = false
    }
}
