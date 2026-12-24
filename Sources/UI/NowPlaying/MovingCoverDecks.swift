import AVFoundation
import QuartzCore

/// The moving cover itself (0.46.0): two players with the same video, so its start can blend in over its end
/// (`MovingLoop`). Silent, and only on this screen.
@MainActor
final class MovingCoverDecks {
    private enum State: Equatable {
        case loading, seeking
        /// The picture has to arrive on screen; counts frames.
        case settling(Int)
        case ready, failed
    }

    private struct Deck {
        let player: AVPlayer
        let layer: AVPlayerLayer
    }

    /// After this many frames it counts as there.
    private static let longestSettling = 30

    private let info: MovingCoverInfo
    /// Only the first seconds are here (0.47.0): it waits at its end.
    private let isStart: Bool
    private let overlap: Double
    private let decks: [Deck]
    /// The one below, solid; the other one blends in over it.
    private var front = 0
    private var isBlending = false
    private var isRunning = false
    private var state = State.loading
    private var target: Double = 0
    private var seeks = 0

    init(_ cover: MovingCover, overlap: Double) {
        info = cover.info
        isStart = cover.isStart
        self.overlap = overlap
        let asset = AVURLAsset(url: cover.video, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        decks = (0..<2).map { _ in
            let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
            player.isMuted = true
            player.allowsExternalPlayback = false
            player.preventsDisplaySleepDuringVideoPlayback = false
            player.automaticallyWaitsToMinimizeStalling = false
            player.actionAtItemEnd = .pause
            let layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspectFill
            return Deck(player: player, layer: layer)
        }
        arrange()
    }

    var layers: [CALayer] { decks.map(\.layer) }
    var isReady: Bool { state == .ready }
    /// Ready or failed: nothing to wait for.
    var isSettled: Bool { state == .ready || state == .failed }
    /// Why it can't play.
    var failure: String? {
        guard state == .failed else { return nil }
        return decks.lazy.compactMap { $0.player.currentItem?.error?.localizedDescription }.first ?? "unknown"
    }

    /// The first seconds have played to their end, and the last picture stays.
    var isWaiting: Bool { isStart && isReady && isRunning && decks[front].player.rate == 0 }

    /// Seconds into the loop.
    var position: Double {
        min(max(0, place(isBlending ? 1 - front : front)), info.duration)
    }

    func setRunning(_ runs: Bool) {
        guard runs != isRunning else { return }
        isRunning = runs
        if isReady { playOrPause() }
    }

    func go(to position: Double) {
        target = position
        if state != .loading, state != .failed { seek() }
    }

    /// Once per frame.
    func tick() {
        switch state {
        case .loading:
            let items = decks.compactMap(\.player.currentItem)
            if items.contains(where: { $0.status == .failed }) {
                state = .failed
            } else if items.allSatisfy({ $0.status == .readyToPlay }) {
                seek()
            }
        case let .settling(frames):
            guard decks[front].layer.isReadyForDisplay || frames >= Self.longestSettling else {
                state = .settling(frames + 1)
                return
            }
            state = .ready
            playOrPause()
        case .ready:
            if isRunning { loop() }
        case .seeking, .failed:
            break
        }
    }

    private func playOrPause() {
        if isRunning { decks[front].player.play() } else { decks[front].player.pause() }
        guard isBlending else { return }
        if isRunning { decks[1 - front].player.play() } else { decks[1 - front].player.pause() }
    }

    private func loop() {
        guard !isStart else { return }
        let back = 1 - front
        if !isBlending {
            // Stopped by itself: it is at its end.
            guard place(front) >= info.duration - overlap || decks[front].player.rate == 0 else { return }
            isBlending = true
            decks[back].player.play()
        }
        let share = MovingLoop.blend(place(back), overlap: overlap)
        withoutAnimation { decks[back].layer.opacity = Float(share) }
        guard share >= 1 else { return }
        isBlending = false
        decks[front].player.pause()
        rewind(front)
        front = back
        arrange()
    }

    private func seek() {
        state = .seeking
        seeks += 1
        let number = seeks
        isBlending = false
        decks.forEach { $0.player.pause() }
        rewind(1 - front)
        arrange()
        decks[front].player.seek(to: time(target), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in self?.arrived(number) }
        }
    }

    private func arrived(_ number: Int) {
        guard number == seeks, state == .seeking else { return }
        state = .settling(0)
    }

    private func rewind(_ deck: Int) {
        decks[deck].player.seek(to: time(0), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func arrange() {
        withoutAnimation {
            for (index, deck) in decks.enumerated() {
                deck.layer.zPosition = index == front ? 0 : 1
                deck.layer.opacity = index == front ? 1 : 0
            }
        }
    }

    private func place(_ deck: Int) -> Double {
        let seconds = decks[deck].player.currentTime().seconds
        return seconds.isFinite ? seconds - info.start : 0
    }

    /// A hair later than asked: before the first picture there is nothing to see.
    private func time(_ position: Double) -> CMTime {
        CMTime(seconds: info.start + position + 0.002, preferredTimescale: 90_000)
    }

    private func withoutAnimation(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}
