import AVFoundation
import Combine
import Foundation
import Observation
import UIKit

/// One song in the play queue.
struct QueueEntry: Identifiable, Equatable {
    enum Status: Equatable {
        case waiting
        case preparing
        /// Preparing failed; tries again later (after 15 s, then when the current song ends).
        case retrying(String)
        case ready
        case playing
        case played
        case skipped(String)
    }

    let id = UUID()
    let videoID: String
    /// Nil when played by bare ID from the debug screen.
    let song: Song?
    var status: Status = .waiting

    var title: String { song?.title ?? videoID }

    var isSkipped: Bool {
        if case .skipped = status { return true }
        return false
    }
}

/// Plays a queue with AVQueuePlayer. Holds at most two items: the current
/// song and the prepared next one, which is resolved as soon as the current
/// one starts playing.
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

    private(set) var state: State = .idle {
        didSet { updateBackgroundMarker() }
    }
    private(set) var queue: [QueueEntry] = []
    private(set) var currentIndex: Int?
    /// The current song's stream.
    private(set) var stream: ResolvedStream?
    /// The current song's real length in seconds (see `realDuration`), if known.
    private(set) var currentDuration: Double?
    /// Full error text, shown on screen and copyable.
    private(set) var errorText: String?
    /// Short failure text for the bar, e.g. "Age-restricted". Nil means generic.
    private(set) var shortError: String?
    /// False when retrying can't help (e.g. age-restricted).
    private(set) var canRetry = true

    var currentEntry: QueueEntry? { currentIndex.flatMap { queue.indices.contains($0) ? queue[$0] : nil } }
    var nowPlaying: Song? { currentEntry?.song }
    var lastVideoID: String? { currentEntry?.videoID }
    var hasNext: Bool { currentIndex.flatMap { nextPlayableIndex(after: $0) } != nil }

    private static let resolveTimeout: Double = 20
    private static let bufferTimeout: Double = 15
    private static let prepareRetryDelay: Duration = .seconds(15)
    private static let maxSkipsInARow = 3
    private static let queueLimit = 20
    /// Stream URLs are reused until this long before they expire.
    private static let cacheMargin: TimeInterval = 10 * 60

    @ObservationIgnored private let resolver: any StreamResolver
    @ObservationIgnored private let metrics: Metrics
    @ObservationIgnored private let player = AVQueuePlayer()
    @ObservationIgnored private var playerObservers: Set<AnyCancellable> = []
    @ObservationIgnored private var itemObservers: [ObjectIdentifier: Set<AnyCancellable>] = [:]
    /// Which queue entry each AVPlayerItem belongs to.
    @ObservationIgnored private var itemEntry: [ObjectIdentifier: UUID] = [:]
    @ObservationIgnored private var entryStream: [UUID: ResolvedStream] = [:]
    @ObservationIgnored private var entryDuration: [UUID: (seconds: Double, source: String)] = [:]
    @ObservationIgnored private var streamCache: [String: ResolvedStream] = [:]
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var prepareTask: Task<Void, Never>?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var prepareAttempts: [UUID: Int] = [:]
    @ObservationIgnored private var playbackRetries: [UUID: Int] = [:]
    @ObservationIgnored private var skipsInARow = 0
    /// The entry the user tapped; its failures are shown instead of skipped.
    @ObservationIgnored private var userStartedEntry: UUID?
    /// The current song ended before the next one was ready: start it as soon as it is.
    @ObservationIgnored private var startNextWhenReady = false
    /// Prepare the next song once the current one makes sound.
    @ObservationIgnored private var needsPrepareNext = false
    @ObservationIgnored private var isInBackground = false

    // Debug
    /// Set while a tap is waiting for first sound.
    @ObservationIgnored private var pendingTiming: (tap: ContinuousClock.Instant, resolved: ContinuousClock.Instant)?
    @ObservationIgnored private var trace: BufferTrace?
    @ObservationIgnored private var soundStartedAt: ContinuousClock.Instant?
    /// When the previous song ended, to measure the gap to the next one.
    @ObservationIgnored private var previousEnded: (at: ContinuousClock.Instant, videoID: String, nextWasReady: Bool)?

    private static let backgroundMarkerKey = "playingInBackgroundSince"

    init(resolver: any StreamResolver, metrics: Metrics) {
        self.resolver = resolver
        self.metrics = metrics

        // A marker left from last time means the app stopped while playing in the background.
        if let since = UserDefaults.standard.object(forKey: Self.backgroundMarkerKey) as? Date {
            metrics.previousSessionEndedWhilePlaying = since
            UserDefaults.standard.removeObject(forKey: Self.backgroundMarkerKey)
        }

        player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                MainActor.assumeIsolated { self?.timeControlChanged(status) }
            }
            .store(in: &playerObservers)

        player.publisher(for: \.currentItem)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] item in
                MainActor.assumeIsolated { self?.currentItemChanged(item) }
            }
            .store(in: &playerObservers)
    }

    // MARK: Controls

    /// Plays `songs[index]` and queues the songs after it.
    func play(_ songs: [Song], startAt index: Int) {
        guard songs.indices.contains(index) else { return }
        let entries = songs[index...].prefix(Self.queueLimit + 1).map { QueueEntry(videoID: $0.videoID, song: $0) }
        replaceQueue(with: entries)
    }

    /// Debug: play one bare video ID.
    func play(videoID: String) {
        let id = videoID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return }
        replaceQueue(with: [QueueEntry(videoID: id, song: nil)])
    }

    func retry() {
        guard let index = currentIndex else { return }
        startEntry(index, userInitiated: true, fresh: true)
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

    func next() {
        guard let index = currentIndex, let next = nextPlayableIndex(after: index) else { return }
        if queue[next].status == .ready, player.items().count > 1 {
            previousEnded = nil
            queue[index].status = .played
            player.advanceToNextItem()
        } else {
            startEntry(next, userInitiated: true)
        }
    }

    /// Restarts the song if it's past 3 s, otherwise goes back one.
    func previous() {
        guard let index = currentIndex else { return }
        let elapsed = player.currentTime().seconds
        if elapsed > 3 || index == 0 {
            player.seek(to: .zero)
            return
        }
        if let previous = queue.indices[..<index].last(where: { !queue[$0].isSkipped }) {
            startEntry(previous, userInitiated: true)
        } else {
            player.seek(to: .zero)
        }
    }

    // MARK: App state

    func appMovedToBackground() {
        isInBackground = true
        updateBackgroundMarker()
    }

    func appBecameActive() {
        isInBackground = false
        updateBackgroundMarker()
    }

    /// Kept only while playing in the background, so it survives only if the
    /// app is stopped while playing (killed by iOS, or force-quit).
    private func updateBackgroundMarker() {
        let playing = state == .playing || state == .buffering || state == .resolving
        if isInBackground && playing {
            if UserDefaults.standard.object(forKey: Self.backgroundMarkerKey) == nil {
                UserDefaults.standard.set(Date(), forKey: Self.backgroundMarkerKey)
            }
        } else {
            UserDefaults.standard.removeObject(forKey: Self.backgroundMarkerKey)
        }
    }

    // MARK: Starting songs

    private func replaceQueue(with entries: [QueueEntry]) {
        queue = entries
        skipsInARow = 0
        prepareAttempts = [:]
        playbackRetries = [:]
        entryStream = [:]
        entryDuration = [:]
        startEntry(0, userInitiated: true)
    }

    /// Clears the player and starts `queue[index]` from scratch.
    private func startEntry(_ index: Int, userInitiated: Bool, fresh: Bool = false) {
        guard queue.indices.contains(index) else { return }
        clearPlayer()

        for i in queue.indices {
            switch queue[i].status {
            case .playing where i != index: queue[i].status = .played
            case .ready, .preparing, .retrying: if i != index { queue[i].status = .waiting }
            default: break
            }
        }
        currentIndex = index
        queue[index].status = .preparing
        userStartedEntry = userInitiated ? queue[index].id : nil
        if fresh { streamCache[queue[index].videoID] = nil }
        errorText = nil
        shortError = nil
        canRetry = true
        stream = nil
        currentDuration = nil
        state = .resolving

        let entry = queue[index]
        let tap = ContinuousClock.now
        loadTask = Task {
            async let network = NetworkProbe.describe()
            do {
                let resolved = try await self.resolve(entry)
                try Task.checkCancellation()
                let item = self.makeItem(resolved, for: entry)
                self.begin(item, entry: entry, tap: userInitiated ? tap : nil, network: await network)
            } catch is CancellationError {
                // Replaced by a newer action.
            } catch {
                guard !Task.isCancelled else { return }
                self.startFailed(entry, error: error)
            }
        }
    }

    /// Puts `item` in the empty player and plays it.
    private func begin(_ item: AVPlayerItem, entry: QueueEntry, tap: ContinuousClock.Instant?, network: String?) {
        guard let index = index(of: entry.id) else { return }
        let ready = ContinuousClock.now
        if let tap {
            pendingTiming = (tap, ready)
            if let resolved = entryStream[entry.id] {
                trace = BufferTrace(
                    start: ready,
                    item: item,
                    player: player,
                    network: network ?? "unknown",
                    stream: StreamURLInfo.describe(resolved.url)
                )
            }
        }
        currentIndex = index
        queue[index].status = .ready
        register(item, for: entry.id)
        player.insert(item, after: nil)
        activateSession()
        player.play()
        state = .buffering
        startWatchdog()
    }

    private func startFailed(_ entry: QueueEntry, error: any Error) {
        guard let index = index(of: entry.id) else { return }
        if entry.id == userStartedEntry {
            queue[index].status = .skipped(Self.shortReason(error))
            fail("Extraction failed", error)
        } else {
            skip(index, error: error)
        }
    }

    /// Marks `queue[index]` skipped and moves on, stopping after too many in a row.
    private func skip(_ index: Int, error: any Error) {
        queue[index].status = .skipped(Self.shortReason(error))
        skipsInARow += 1
        metrics.recordQueueEvent("Skipped \(queue[index].videoID): \(Self.shortReason(error))")
        if skipsInARow >= Self.maxSkipsInARow {
            fail("Stopped after \(Self.maxSkipsInARow) songs in a row couldn't play", error)
            return
        }
        if let next = nextPlayableIndex(after: index) {
            startEntry(next, userInitiated: false)
        } else {
            clearPlayer()
            state = .idle
        }
    }

    // MARK: Preparing the next song

    private func prepareNext() {
        guard let current = currentIndex, let next = nextPlayableIndex(after: current) else { return }
        switch queue[next].status {
        case .waiting, .played:
            queue[next].status = .preparing
            runPrepare(queue[next])
        default:
            break
        }
    }

    private func runPrepare(_ entry: QueueEntry) {
        prepareTask?.cancel()
        prepareTask = Task {
            do {
                let resolved = try await self.resolve(entry)
                try Task.checkCancellation()
                self.prepared(entry, stream: resolved)
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                self.prepareFailed(entry, error: error)
            }
        }
    }

    private func prepared(_ entry: QueueEntry, stream: ResolvedStream) {
        guard let index = index(of: entry.id) else { return }
        let item = makeItem(stream, for: entry)
        if startNextWhenReady {
            // The current song already ended; nothing is playing.
            startNextWhenReady = false
            begin(item, entry: entry, tap: nil, network: nil)
            return
        }
        guard let current = currentIndex, nextPlayableIndex(after: current) == index else { return }
        queue[index].status = .ready
        register(item, for: entry.id)
        player.insert(item, after: player.items().last)
    }

    private func prepareFailed(_ entry: QueueEntry, error: any Error) {
        guard let index = index(of: entry.id) else { return }
        let attempts = (prepareAttempts[entry.id] ?? 0) + 1
        prepareAttempts[entry.id] = attempts
        metrics.recordQueueEvent("Preparing \(entry.videoID) failed (attempt \(attempts)): \(Self.shortReason(error))")

        if (error as? ResolverError)?.plainMessage != nil {
            // Permanent (age-restricted): skip at once and prepare the one after.
            queue[index].status = .skipped(Self.shortReason(error))
            skipsInARow += 1
            if startNextWhenReady {
                startNextWhenReady = false
                skip(index, error: error)
            } else {
                prepareNext()
            }
            return
        }
        if startNextWhenReady {
            // The current song has ended and this was the last try.
            startNextWhenReady = false
            skip(index, error: error)
            return
        }
        queue[index].status = .retrying(Self.shortReason(error))
        if attempts == 1 {
            prepareTask = Task {
                try? await Task.sleep(for: Self.prepareRetryDelay)
                guard !Task.isCancelled, let i = self.index(of: entry.id), case .retrying = self.queue[i].status else { return }
                self.queue[i].status = .preparing
                self.runPrepare(entry)
            }
        }
        // After the second failure: one more try when the current song ends (see `itemEnded`).
    }

    // MARK: Player events

    private func currentItemChanged(_ item: AVPlayerItem?) {
        guard let item, let entryID = itemEntry[ObjectIdentifier(item)], let index = index(of: entryID) else { return }
        if let current = currentIndex, current != index, queue[current].status == .playing {
            queue[current].status = .played
        }
        currentIndex = index
        queue[index].status = .playing
        stream = entryStream[entryID]
        currentDuration = entryDuration[entryID]?.seconds
        soundStartedAt = nil
        if state != .paused { state = .buffering }
        needsPrepareNext = true
        startWatchdog()
    }

    private func itemEnded(_ item: AVPlayerItem) {
        guard let entryID = itemEntry[ObjectIdentifier(item)], let index = index(of: entryID) else { return }
        let real = entryDuration[entryID]
        metrics.recordEnd(
            videoID: queue[index].videoID,
            itemSeconds: item.currentTime().seconds,
            avDuration: item.duration.seconds,
            realDuration: real?.seconds,
            realSource: real?.source,
            wallSeconds: soundStartedAt.map { (ContinuousClock.now - $0).milliseconds / 1000 }
        )
        queue[index].status = .played
        watchdog?.cancel()

        guard let next = nextPlayableIndex(after: index) else {
            previousEnded = nil
            state = .idle
            return
        }
        let nextIsQueued = player.items().contains { $0 !== item }
        previousEnded = (ContinuousClock.now, queue[index].videoID, nextIsQueued)

        if nextIsQueued {
            // AVQueuePlayer advances by itself; make sure it did.
            Task {
                try? await Task.sleep(for: .seconds(1))
                if self.player.currentItem === item {
                    self.metrics.recordQueueEvent("Queue didn't advance at end time; advancing manually")
                    self.player.advanceToNextItem()
                }
            }
            return
        }

        // The next song isn't ready yet.
        currentIndex = next
        state = .resolving
        switch queue[next].status {
        case .preparing:
            startNextWhenReady = true
        default:
            // Waiting, or failed twice: one more try now, then skip.
            prepareTask?.cancel()
            queue[next].status = .preparing
            startNextWhenReady = true
            runPrepare(queue[next])
        }
    }

    private func itemFailed(_ item: AVPlayerItem, title: String, error: (any Error)?) {
        guard let entryID = itemEntry[ObjectIdentifier(item)], let index = index(of: entryID) else { return }
        let entry = queue[index]
        streamCache[entry.videoID] = nil

        guard player.currentItem === item else {
            // The prepared next song failed while loading: drop it; it's tried again when needed.
            unregister(item)
            player.remove(item)
            queue[index].status = .waiting
            metrics.recordQueueEvent("Prepared \(entry.videoID) failed while loading: \(error?.localizedDescription ?? title)")
            return
        }

        let retries = playbackRetries[entryID] ?? 0
        if retries == 0 {
            // Resolve once more (the URL may have been rejected), then give up.
            playbackRetries[entryID] = 1
            metrics.recordQueueEvent("\(entry.videoID) failed while playing; resolving again")
            startEntry(index, userInitiated: entryID == userStartedEntry, fresh: true)
        } else if entryID == userStartedEntry {
            fail(title, error)
        } else {
            skip(index, error: error ?? ResolverError.noPlayableAudio(totalStreams: 0, audioOnly: 0))
        }
    }

    private func timeControlChanged(_ status: AVPlayer.TimeControlStatus) {
        switch status {
        case .playing:
            watchdog?.cancel()
            let sound = ContinuousClock.now
            if soundStartedAt == nil { soundStartedAt = sound }
            skipsInARow = 0
            if let timing = pendingTiming {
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
            if let ended = previousEnded {
                metrics.recordQueueEvent(String(
                    format: "Gap %@ -> %@: %.0f ms (next was %@)",
                    ended.videoID, lastVideoID ?? "?", (sound - ended.at).milliseconds,
                    ended.nextWasReady ? "ready" : "not ready"
                ))
                previousEnded = nil
            }
            if state != .failed { state = .playing }
            if needsPrepareNext {
                needsPrepareNext = false
                prepareNext()
            }
        case .waitingToPlayAtSpecifiedRate:
            if state == .playing {
                state = .buffering
                startWatchdog()
            }
        case .paused:
            // iOS paused us (call, Siri, headphones unplugged): show it.
            // Events arrive late; the rate is the current truth (0 = really paused).
            if (state == .playing || state == .buffering) && player.rate == 0 && player.currentItem != nil {
                watchdog?.cancel()
                pendingTiming = nil
                state = .paused
            }
        @unknown default:
            break
        }
    }

    // MARK: Helpers

    /// Returns a cached stream if it is far from expiring, otherwise resolves one.
    private func resolve(_ entry: QueueEntry) async throws -> ResolvedStream {
        if let cached = streamCache[entry.videoID],
           let expires = cached.expiresAt, expires.timeIntervalSinceNow > Self.cacheMargin {
            entryStream[entry.id] = cached
            metrics.recordSolve(videoID: entry.videoID, ms: 0, background: isInBackground, timing: nil, note: "cached URL")
            return cached
        }
        let background = isInBackground
        let resolver = self.resolver
        let id = entry.videoID
        let start = ContinuousClock.now
        do {
            let resolved = try await withTimeout(Self.resolveTimeout, what: "Extraction") {
                try await resolver.audioStream(for: id)
            }
            streamCache[id] = resolved
            entryStream[entry.id] = resolved
            metrics.recordSolve(
                videoID: id,
                ms: (ContinuousClock.now - start).milliseconds,
                background: background || isInBackground,
                timing: resolved.timing,
                note: nil
            )
            return resolved
        } catch {
            if !(error is CancellationError) {
                metrics.recordSolve(
                    videoID: id,
                    ms: (ContinuousClock.now - start).milliseconds,
                    background: background || isInBackground,
                    timing: nil,
                    note: "failed: \(Self.shortReason(error))"
                )
            }
            throw error
        }
    }

    /// The song's real length. AVPlayer reports about twice the real length
    /// for YouTube's m4a audio, so playback is stopped at this time instead.
    private static func realDuration(_ stream: ResolvedStream, song: Song?) -> (seconds: Double, source: String)? {
        if let seconds = stream.duration, seconds > 0 {
            return (seconds, "URL dur")
        }
        if let seconds = song?.durationSeconds, seconds > 0 {
            // Whole seconds, rounded down by the service: allow 1 s so the end isn't cut.
            return (seconds + 1, "search length +1 s")
        }
        return nil
    }

    private func makeItem(_ stream: ResolvedStream, for entry: QueueEntry) -> AVPlayerItem {
        let item = AVPlayerItem(url: stream.url)
        entryStream[entry.id] = stream
        if let real = Self.realDuration(stream, song: entry.song) {
            item.forwardPlaybackEndTime = CMTime(seconds: real.seconds, preferredTimescale: 1000)
            entryDuration[entry.id] = real
        } else {
            entryDuration[entry.id] = nil
            metrics.recordQueueEvent("No real duration for \(entry.videoID): using AVPlayer's end")
        }
        return item
    }

    private func register(_ item: AVPlayerItem, for entryID: UUID) {
        let key = ObjectIdentifier(item)
        itemEntry[key] = entryID
        var observers = Set<AnyCancellable>()

        item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] status in
                MainActor.assumeIsolated {
                    guard status == .failed, let item else { return }
                    self?.itemFailed(item, title: "Playback failed", error: item.error)
                }
            }
            .store(in: &observers)

        NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] note in
                let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                MainActor.assumeIsolated {
                    guard let item else { return }
                    self?.itemFailed(item, title: "Playback stopped", error: error)
                }
            }
            .store(in: &observers)

        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] _ in
                MainActor.assumeIsolated {
                    guard let item else { return }
                    self?.itemEnded(item)
                }
            }
            .store(in: &observers)

        itemObservers[key] = observers
    }

    private func unregister(_ item: AVPlayerItem) {
        let key = ObjectIdentifier(item)
        itemObservers[key] = nil
        itemEntry[key] = nil
    }

    private func clearPlayer() {
        loadTask?.cancel()
        prepareTask?.cancel()
        watchdog?.cancel()
        startNextWhenReady = false
        needsPrepareNext = false
        pendingTiming = nil
        trace = nil
        soundStartedAt = nil
        previousEnded = nil
        player.pause()
        player.removeAllItems()
        itemObservers = [:]
        itemEntry = [:]
    }

    private func index(of entryID: UUID) -> Int? {
        queue.firstIndex { $0.id == entryID }
    }

    private func nextPlayableIndex(after index: Int) -> Int? {
        queue.indices.first { $0 > index && !queue[$0].isSkipped }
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
        prepareTask?.cancel()
        pendingTiming = nil
        trace = nil
        startNextWhenReady = false
        player.pause()
        state = .failed
        if let resolverError = error as? ResolverError, let plain = resolverError.plainMessage {
            // Known, permanent reasons get plain words instead of the raw error.
            errorText = plain
            shortError = resolverError.shortLabel
            canRetry = false
        } else {
            errorText = Self.describe(title, error)
            shortError = nil
            canRetry = true
        }
    }

    private func activateSession() {
        do {
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            metrics.audioSessionError = "setActive: \(error.localizedDescription)"
        }
    }

    private static func shortReason(_ error: any Error) -> String {
        if let resolverError = error as? ResolverError, let label = resolverError.shortLabel {
            return label
        }
        if error is TimeoutError { return "timed out" }
        if let urlError = error as? URLError {
            return urlError.code == .notConnectedToInternet ? "offline" : "network error \(urlError.code.rawValue)"
        }
        return error.localizedDescription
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
