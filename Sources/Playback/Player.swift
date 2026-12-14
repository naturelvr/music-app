import AVFoundation
import Combine
import Foundation
import Observation

@MainActor
@Observable
final class Player {
    enum State: Equatable {
        case idle
        case resolving
        case buffering
        case playing
        case paused
        case failed
    }

    private(set) var state: State = .idle
    private(set) var stream: ResolvedStream?
    /// Full error text, shown on screen and copyable.
    private(set) var errorText: String?
    private(set) var lastVideoID: String?
    /// What the now-playing bar shows. Nil when played by bare ID.
    private(set) var nowPlaying: Song?
    /// Short failure text for the bar, e.g. "Age-restricted". Nil means generic.
    private(set) var shortError: String?
    /// False when retrying can't help (e.g. age-restricted).
    private(set) var canRetry = true

    private static let resolveTimeout: Double = 20
    private static let bufferTimeout: Double = 15

    @ObservationIgnored private let resolver: any StreamResolver
    @ObservationIgnored private let metrics: Metrics
    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var playerObservers: Set<AnyCancellable> = []
    @ObservationIgnored private var itemObservers: Set<AnyCancellable> = []
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    /// Set while a tap is waiting for first sound.
    @ObservationIgnored private var pendingTiming: (tap: ContinuousClock.Instant, resolved: ContinuousClock.Instant)?
    /// Debug: what AVPlayer does between play() and sound.
    @ObservationIgnored private var trace: BufferTrace?
    /// Debug: when sound started, to compare real time played with the song's length.
    @ObservationIgnored private var soundStartedAt: ContinuousClock.Instant?

    init(resolver: any StreamResolver, metrics: Metrics) {
        self.resolver = resolver
        self.metrics = metrics

        player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                MainActor.assumeIsolated { self?.timeControlChanged(status) }
            }
            .store(in: &playerObservers)
    }

    // MARK: Controls

    func play(_ song: Song) {
        play(videoID: song.videoID, song: song)
    }

    func play(videoID: String, song: Song? = nil) {
        let id = videoID.trimmingCharacters(in: .whitespacesAndNewlines)
        reset()
        lastVideoID = id
        nowPlaying = song
        state = .resolving
        let tap = ContinuousClock.now
        let resolver = self.resolver

        loadTask = Task {
            // Debug: network type, read once, alongside extraction.
            async let network = NetworkProbe.describe()
            do {
                let resolved = try await withTimeout(Self.resolveTimeout, what: "Extraction") {
                    try await resolver.audioStream(for: id)
                }
                try Task.checkCancellation()
                self.start(resolved, tap: tap, network: await network)
            } catch is CancellationError {
                // A newer tap replaced this one.
            } catch {
                guard !Task.isCancelled else { return }
                self.fail("Extraction failed", error)
            }
        }
    }

    func retry() {
        guard let id = lastVideoID else { return }
        play(videoID: id, song: nowPlaying)
    }

    func togglePause() {
        switch state {
        case .playing, .buffering:
            player.pause()
            watchdog?.cancel()
            state = .paused
        case .paused:
            activateSession()
            player.play()
            state = .buffering
            startWatchdog()
        default:
            break
        }
    }

    // MARK: Internals

    private func reset() {
        loadTask?.cancel()
        watchdog?.cancel()
        itemObservers.removeAll()
        player.pause()
        player.replaceCurrentItem(with: nil)
        pendingTiming = nil
        trace = nil
        soundStartedAt = nil
        stream = nil
        errorText = nil
        shortError = nil
        canRetry = true
    }

    private func start(_ resolved: ResolvedStream, tap: ContinuousClock.Instant, network: String) {
        stream = resolved
        let ready = ContinuousClock.now
        pendingTiming = (tap, ready)
        state = .buffering

        let item = AVPlayerItem(url: resolved.url)
        observe(item)
        trace = BufferTrace(
            start: ready,
            item: item,
            player: player,
            network: network,
            stream: StreamURLInfo.describe(resolved.url)
        )
        player.replaceCurrentItem(with: item)
        activateSession()
        player.play()
        startWatchdog()
    }

    private func observe(_ item: AVPlayerItem) {
        item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] status in
                MainActor.assumeIsolated {
                    guard status == .failed else { return }
                    self?.fail("Playback failed", item?.error)
                }
            }
            .store(in: &itemObservers)

        NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                MainActor.assumeIsolated { self?.fail("Playback stopped", error) }
            }
            .store(in: &itemObservers)

        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let item {
                        self.metrics.recordEnd(
                            videoID: self.lastVideoID ?? "?",
                            itemSeconds: item.currentTime().seconds,
                            itemDuration: item.duration.seconds,
                            wallSeconds: self.soundStartedAt.map { (ContinuousClock.now - $0).milliseconds / 1000 }
                        )
                    }
                    self.watchdog?.cancel()
                    self.state = .idle
                }
            }
            .store(in: &itemObservers)
    }

    private func timeControlChanged(_ status: AVPlayer.TimeControlStatus) {
        switch status {
        case .playing:
            watchdog?.cancel()
            if let timing = pendingTiming {
                let sound = ContinuousClock.now
                soundStartedAt = sound
                let buffer = trace?.finish(item: player.currentItem)
                trace = nil
                metrics.recordTapToSound(
                    videoID: lastVideoID ?? "?",
                    tap: timing.tap,
                    resolved: timing.resolved,
                    sound: sound,
                    extract: stream?.timing,
                    buffer: buffer
                )
                pendingTiming = nil
            }
            if state != .failed { state = .playing }
        case .waitingToPlayAtSpecifiedRate:
            if state == .playing {
                state = .buffering
                startWatchdog()
            }
        case .paused:
            // iOS paused us (call, Siri, headphones unplugged): show it, so
            // the screen never claims to be playing in silence.
            // Events arrive late: swapping in a new item can deliver "paused"
            // after play() was called. The rate is the current truth: play()
            // sets it to 1, a real pause sets it to 0.
            if (state == .playing || state == .buffering) && player.rate == 0 {
                watchdog?.cancel()
                pendingTiming = nil
                state = .paused
            }
        @unknown default:
            break
        }
    }

    /// Fails with a visible error if buffering doesn't turn into sound in time.
    private func startWatchdog() {
        watchdog?.cancel()
        watchdog = Task {
            try? await Task.sleep(for: .seconds(Self.bufferTimeout))
            guard !Task.isCancelled, self.state == .buffering else { return }
            let reason = self.player.reasonForWaitingToPlay?.rawValue ?? "unknown"
            self.fail("Buffering took longer than \(Int(Self.bufferTimeout)) s (reason: \(reason))", nil)
        }
    }

    private func fail(_ title: String, _ error: (any Error)?) {
        watchdog?.cancel()
        pendingTiming = nil
        trace = nil
        player.pause()
        state = .failed
        if let resolverError = error as? ResolverError, let plain = resolverError.plainMessage {
            // Known, permanent reasons get plain words instead of the raw error.
            errorText = plain
            shortError = resolverError.shortLabel
            canRetry = false
        } else {
            errorText = Self.describe(title, error)
        }
    }

    private func activateSession() {
        do {
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            metrics.audioSessionError = "setActive: \(error.localizedDescription)"
        }
    }

    private static func describe(_ title: String, _ error: (any Error)?) -> String {
        guard let error else { return title }
        var lines = [title, error.localizedDescription]
        var nsError: NSError? = error as NSError
        while let current = nsError {
            lines.append("\(current.domain) \(current.code)")
            nsError = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        lines.append(String(reflecting: error))
        return lines.joined(separator: "\n")
    }
}
