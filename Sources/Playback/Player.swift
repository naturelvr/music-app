import AVFoundation
import Combine
import Foundation
import MediaPlayer
import Observation
import UIKit

/// One song in the play queue.
struct QueueEntry: Identifiable, Equatable {
    enum Status: Equatable {
        case waiting
        case preparing
        /// Preparing failed; tries again later.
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
    /// The search query and the position in its results, for the "not available" log.
    let query: String?
    let position: Int?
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
///
/// Failure rules:
/// - Bot check (a client's reason says so): stop, no skipping or retrying; no
///   extraction for 5, then 15, then 60 minutes. One manual retry in the first back-off.
/// - Network errors and timeouts: wait for the network and retry; never skipped,
///   never counted toward the skip limit.
/// - Age-restricted / not available: skipped, counted.
/// - Other extraction errors: retried (15 s, then at song end), then skipped, counted.
/// - 3 skips in a row: stop (after the current song, if one is playing).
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
        didSet {
            updateBackgroundMarker()
            updateNowPlaying()
        }
    }
    private(set) var queue: [QueueEntry] = []
    private(set) var currentIndex: Int?
    /// The current song's stream.
    private(set) var stream: ResolvedStream?
    /// The current song's real length in seconds, if known.
    private(set) var currentDuration: Double?
    /// Full error text, shown on screen and copyable.
    private(set) var errorText: String?
    /// Short failure text for the bar. Nil means generic.
    private(set) var shortError: String?
    /// Whether Retry works right now.
    private(set) var canRetry = true
    /// When Retry becomes available (end of a bot-check back-off).
    private(set) var retryAvailableAt: Date?
    /// Overrides the bar's subtitle, e.g. "Waiting for network…".
    private(set) var statusNote: String?

    var currentEntry: QueueEntry? { currentIndex.flatMap { queue.indices.contains($0) ? queue[$0] : nil } }
    var nowPlaying: Song? { currentEntry?.song }
    var lastVideoID: String? { currentEntry?.videoID }
    var hasNext: Bool { currentIndex.flatMap { nextPlayableIndex(after: $0) } != nil }

    private static let resolveTimeout: Double = 20
    private static let bufferTimeout: Double = 15
    private static let prepareRetryDelay: Duration = .seconds(15)
    private static let networkRetryDelays: [Duration] = [.seconds(5), .seconds(15), .seconds(30), .seconds(60)]
    private static let maxNetworkAttempts = 6
    /// Minimum time between an extraction failure and the next extraction.
    private static let failureSpacing: Duration = .seconds(3)
    private static let maxSkipsInARow = 3
    private static let queueLimit = 20
    /// Stream URLs are reused until this long before they expire.
    private static let cacheMargin: TimeInterval = 10 * 60

    private enum FailureKind { case network, botCheck, backingOff, permanent, other }
    private enum StopReason { case botCheck, skipLimit(String) }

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
    @ObservationIgnored private var networkAttempts: [UUID: Int] = [:]
    @ObservationIgnored private var playbackRetries: [UUID: Int] = [:]
    /// Where to continue a song that is resolved again after failing mid-way.
    @ObservationIgnored private var resumeAt: [UUID: CMTime] = [:]
    @ObservationIgnored private var skipsInARow = 0
    /// The entry the user tapped; its failures are shown instead of skipped.
    @ObservationIgnored private var userStartedEntry: UUID?
    /// The current song ended before the next one was ready: start it as soon as it is.
    @ObservationIgnored private var startNextWhenReady = false
    /// Prepare the next song once the current one makes sound.
    @ObservationIgnored private var needsPrepareNext = false
    /// Stop when the current song ends instead of moving on.
    @ObservationIgnored private var stopAfterCurrent: StopReason?
    @ObservationIgnored private var backoff = BotCheckBackoff.load()
    @ObservationIgnored private var bypassBackoffOnce = false
    @ObservationIgnored private var lastExtractionFailure: ContinuousClock.Instant?
    @ObservationIgnored private var isInBackground = false
    @ObservationIgnored private var nowPlayingCenter: NowPlaying?

    // Debug
    @ObservationIgnored private var pendingTiming: (tap: ContinuousClock.Instant, resolved: ContinuousClock.Instant)?
    @ObservationIgnored private var trace: BufferTrace?
    @ObservationIgnored private var soundStartedAt: ContinuousClock.Instant?
    @ObservationIgnored private var previousEnded: (at: ContinuousClock.Instant, videoID: String, nextWasReady: Bool)?

    private static let backgroundMarkerKey = "playingInBackgroundSince"

    init(resolver: any StreamResolver, metrics: Metrics) {
        self.resolver = resolver
        self.metrics = metrics

        if let since = UserDefaults.standard.object(forKey: Self.backgroundMarkerKey) as? Date {
            metrics.previousSessionEndedWhilePlaying = since
            UserDefaults.standard.removeObject(forKey: Self.backgroundMarkerKey)
        }
        if backoff.isActive() {
            metrics.recordQueueEvent("Bot-check back-off active until \(Self.clock(backoff.until))")
        }

        nowPlayingCenter = NowPlaying(handlers: NowPlaying.Handlers(
            play: { [weak self] in self?.remotePlay() ?? false },
            pause: { [weak self] in self?.remotePause() ?? false },
            toggle: { [weak self] in
                guard let self else { return false }
                return self.state == .playing || self.state == .buffering ? self.remotePause() : self.remotePlay()
            },
            next: { [weak self] in
                guard let self, self.hasNext else { return false }
                self.next()
                return true
            },
            previous: { [weak self] in
                guard let self, self.currentIndex != nil else { return false }
                self.previous()
                return true
            },
            seek: { [weak self] seconds in self?.seek(to: seconds) ?? false },
            log: { [weak self] line in self?.metrics.recordQueueEvent(line) }
        ))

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
    func play(_ songs: [Song], startAt index: Int, query: String? = nil) {
        guard songs.indices.contains(index) else { return }
        let entries = songs.indices[index...].prefix(Self.queueLimit + 1).map { i in
            QueueEntry(videoID: songs[i].videoID, song: songs[i], query: query, position: i + 1)
        }
        replaceQueue(with: entries)
    }

    /// Debug: play one bare video ID.
    func play(videoID: String) {
        let id = videoID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return }
        replaceQueue(with: [QueueEntry(videoID: id, song: nil, query: nil, position: nil)])
    }

    /// Whether Retry should be offered at `date`.
    func retryEnabled(at date: Date) -> Bool {
        if let until = retryAvailableAt, until <= date { return true }
        return canRetry
    }

    func retry() {
        guard let index = currentIndex, retryEnabled(at: Date()) else { return }
        if backoff.isActive() {
            guard backoff.manualRetryAvailable else { return }
            backoff.useManualRetry()
            backoff.save()
            bypassBackoffOnce = true
            metrics.recordQueueEvent("Manual retry during bot-check back-off")
        }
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
        if player.currentTime().seconds > 3 || index == 0 {
            _ = seek(to: 0)
            return
        }
        if let previous = queue.indices[..<index].last(where: { !queue[$0].isSkipped }) {
            startEntry(previous, userInitiated: true)
        } else {
            _ = seek(to: 0)
        }
    }

    /// Seeks within the real length (never into AVPlayer's doubled part).
    @discardableResult
    func seek(to seconds: Double) -> Bool {
        guard player.currentItem != nil else { return false }
        var target = max(seconds, 0)
        if let duration = currentDuration { target = min(target, max(duration - 0.5, 0)) }
        player.seek(to: CMTime(seconds: target, preferredTimescale: 1000)) { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.updateNowPlaying() } }
        }
        return true
    }

    // MARK: Remote commands

    private func remotePlay() -> Bool {
        switch state {
        case .paused:
            togglePause()
            return true
        case .failed where retryEnabled(at: Date()):
            retry()
            return true
        default:
            return false
        }
    }

    private func remotePause() -> Bool {
        guard state == .playing || state == .buffering else { return false }
        togglePause()
        return true
    }

    // MARK: Lock screen info

    private func updateNowPlaying() {
        guard let nowPlayingCenter else { return }
        let entry = currentEntry
        let artist: String? = switch state {
        case .failed: shortError ?? "Can't play – open the app"
        default: entry?.song?.artist
        }
        let playbackState: MPNowPlayingPlaybackState = switch state {
        case .playing, .buffering, .resolving: .playing
        case .paused, .failed: .paused
        case .idle: .stopped
        }
        let elapsed = player.currentItem == nil ? 0 : player.currentTime().seconds
        nowPlayingCenter.update(NowPlaying.Snapshot(
            entryID: entry?.id,
            title: entry?.title ?? "",
            artist: artist,
            album: entry?.song?.album,
            artworkURL: entry?.song?.artworkURL,
            duration: currentDuration,
            elapsed: elapsed.isFinite ? elapsed : 0,
            playing: state == .playing,
            playbackState: playbackState,
            queueIndex: currentIndex,
            queueCount: queue.count,
            hasNext: hasNext,
            hasCurrent: entry != nil
        ))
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
        stopAfterCurrent = nil
        prepareAttempts = [:]
        networkAttempts = [:]
        playbackRetries = [:]
        resumeAt = [:]
        entryStream = [:]
        entryDuration = [:]
        startEntry(0, userInitiated: true)
    }

    /// Starts `queue[index]` from scratch. With `keepNext`, a prepared next song stays queued.
    private func startEntry(_ index: Int, userInitiated: Bool, fresh: Bool = false, keepNext: Bool = false) {
        guard queue.indices.contains(index) else { return }
        let keptNext: (item: AVPlayerItem, entryID: UUID)? = keepNext
            ? player.items().first { $0 !== player.currentItem }.flatMap { item in
                itemEntry[ObjectIdentifier(item)].map { (item, $0) }
            }
            : nil
        clearPlayer()

        for i in queue.indices where i != index {
            switch queue[i].status {
            case .playing: queue[i].status = .played
            case .ready where queue[i].id == keptNext?.entryID: break
            case .ready, .preparing, .retrying: queue[i].status = .waiting
            default: break
            }
        }
        currentIndex = index
        queue[index].status = .preparing
        if userInitiated {
            userStartedEntry = queue[index].id
            stopAfterCurrent = nil
        } else if !keepNext {
            userStartedEntry = nil
        }
        if fresh { streamCache[queue[index].videoID] = nil }
        errorText = nil
        shortError = nil
        canRetry = true
        retryAvailableAt = nil
        statusNote = nil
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
                self.begin(item, entry: entry, tap: userInitiated ? tap : nil, network: await network, keptNext: keptNext)
            } catch is CancellationError {
                // Replaced by a newer action.
            } catch {
                guard !Task.isCancelled else { return }
                if let keptNext, let i = self.index(of: keptNext.entryID), self.queue[i].status == .ready {
                    self.queue[i].status = .waiting
                }
                self.startFailed(entry, error: error)
            }
        }
    }

    /// Puts `item` in the empty player and plays it.
    private func begin(_ item: AVPlayerItem, entry: QueueEntry, tap: ContinuousClock.Instant?, network: String?,
                       keptNext: (item: AVPlayerItem, entryID: UUID)? = nil) {
        guard let index = index(of: entry.id) else { return }
        let ready = ContinuousClock.now
        if let tap {
            pendingTiming = (tap, ready)
            if let resolved = entryStream[entry.id] {
                trace = BufferTrace(start: ready, item: item, player: player, network: network ?? "unknown",
                                    stream: StreamURLInfo.describe(resolved.url))
            }
        }
        currentIndex = index
        queue[index].status = .ready
        statusNote = nil
        register(item, for: entry.id)
        player.insert(item, after: nil)
        if let keptNext, let nextIndex = self.index(of: keptNext.entryID) {
            if player.canInsert(keptNext.item, after: item) {
                register(keptNext.item, for: keptNext.entryID)
                player.insert(keptNext.item, after: item)
            } else {
                queue[nextIndex].status = .waiting
            }
        }
        activateSession()
        player.play()
        state = .buffering
        startWatchdog()
    }

    /// The current song couldn't be resolved (nothing is playing).
    private func startFailed(_ entry: QueueEntry, error: any Error) {
        guard let index = index(of: entry.id) else { return }
        let userStarted = entry.id == userStartedEntry
        switch Self.kind(of: error) {
        case .botCheck:
            botCheckHit(error)
        case .backingOff:
            queue[index].status = .waiting
            failForBackoff()
        case .network:
            queue[index].status = .retrying(Self.shortReason(error))
            let scheduled = scheduleNetworkRetry(for: entry, slot: \.loadTask) { [weak self] in
                self?.startEntry(index, userInitiated: userStarted)
            }
            if !scheduled { fail("Network keeps failing", error) }
        case .permanent, .other:
            if userStarted {
                queue[index].status = .skipped(Self.shortReason(error))
                fail("Extraction failed", error)
            } else if !registerSkip(index, error: error) {
                moveOn(after: index)
            }
        }
    }

    /// Starts the next playable song after `index`, or ends the queue.
    private func moveOn(after index: Int) {
        if let next = nextPlayableIndex(after: index) {
            startEntry(next, userInitiated: false)
        } else {
            clearPlayer()
            state = .idle
        }
    }

    // MARK: Preparing the next song

    private func prepareNext() {
        guard stopAfterCurrent == nil,
              let current = currentIndex, let next = nextPlayableIndex(after: current) else { return }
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
        if startNextWhenReady {
            // The current song has ended: this is now the song to start.
            startNextWhenReady = false
            startFailed(entry, error: error)
            return
        }
        switch Self.kind(of: error) {
        case .botCheck:
            botCheckHit(error)
        case .backingOff:
            queue[index].status = .waiting
            stopAfterCurrent = .botCheck
        case .network:
            queue[index].status = .retrying(Self.shortReason(error))
            _ = scheduleNetworkRetry(for: entry, slot: \.prepareTask) { [weak self] in
                guard let self, let i = self.index(of: entry.id), case .retrying = self.queue[i].status else { return }
                self.queue[i].status = .preparing
                self.runPrepare(entry)
            }
            // If the retries run out, the song is tried once more when the current one ends.
        case .permanent:
            if !registerSkip(index, error: error) { prepareNext() }
        case .other:
            let attempts = (prepareAttempts[entry.id] ?? 0) + 1
            prepareAttempts[entry.id] = attempts
            metrics.recordQueueEvent("Preparing \(entry.videoID) failed (attempt \(attempts)): \(Self.shortReason(error))")
            queue[index].status = .retrying(Self.shortReason(error))
            if attempts == 1 {
                prepareTask = Task {
                    try? await Task.sleep(for: Self.prepareRetryDelay)
                    guard !Task.isCancelled, let i = self.index(of: entry.id), case .retrying = self.queue[i].status else { return }
                    self.queue[i].status = .preparing
                    self.runPrepare(entry)
                }
            }
            // After the second failure: one more try when the current song ends.
        }
    }

    // MARK: Failure policies

    /// Marks `queue[index]` skipped. Returns true if that hit the skip limit (and stopped).
    @discardableResult
    private func registerSkip(_ index: Int, error: any Error) -> Bool {
        let reason = Self.shortReason(error)
        queue[index].status = .skipped(reason)
        skipsInARow += 1
        metrics.recordQueueEvent("Skipped \(queue[index].videoID) (\(skipsInARow) in a row): \(reason)")
        guard skipsInARow >= Self.maxSkipsInARow else { return false }

        let message = "Stopped: \(Self.maxSkipsInARow) songs in a row couldn't play. Last: \(reason)."
        prepareTask?.cancel()
        if player.currentItem != nil {
            stopAfterCurrent = .skipLimit(message)
            metrics.recordQueueEvent("Skip limit reached; stopping after the current song")
        } else {
            fail(message, nil)
        }
        return true
    }

    /// Stops the queue after a bot check and starts (or extends) the back-off.
    private func botCheckHit(_ error: any Error) {
        backoff.trigger()
        backoff.save()
        prepareTask?.cancel()
        startNextWhenReady = false
        for i in queue.indices where i != currentIndex {
            switch queue[i].status {
            case .preparing, .retrying, .ready: queue[i].status = .waiting
            default: break
            }
        }
        let reason: String
        if case let .refused(.botCheck, botReason, _)? = error as? ResolverError {
            reason = botReason
        } else {
            reason = error.localizedDescription
        }
        metrics.recordQueueEvent("Bot check (\"\(reason)\"): no extraction until \(Self.clock(backoff.until))")

        if player.currentItem != nil && (state == .playing || state == .buffering || state == .paused) {
            // The current song is already streaming; let it finish, then stop.
            stopAfterCurrent = .botCheck
            for item in player.items() where item !== player.currentItem {
                unregister(item)
                player.remove(item)
            }
        } else {
            failForBackoff(reason: reason)
        }
    }

    private func failForBackoff(reason: String? = nil) {
        clearPlayer()
        state = .failed
        let until = Self.clock(backoff.until)
        var text = "YouTube asked to confirm that this isn't a bot"
        if let reason { text += " (\"\(reason)\")" }
        text += ". To avoid making it worse, the app won't contact YouTube until \(until)."
        if backoff.manualRetryAvailable {
            text += " You can try once before then with Retry."
        }
        errorText = text
        shortError = "Bot check: paused until \(until)"
        canRetry = backoff.manualRetryAvailable
        retryAvailableAt = backoff.until
        statusNote = nil
        updateNowPlaying()
    }

    /// Waits for the network (or a delay, if online) and runs `action`. Offline waits
    /// don't count as attempts. Returns false if the attempts are used up.
    private func scheduleNetworkRetry(for entry: QueueEntry,
                                      slot: ReferenceWritableKeyPath<Player, Task<Void, Never>?>,
                                      action: @escaping @MainActor () -> Void) -> Bool {
        let used = networkAttempts[entry.id] ?? 0
        guard used < Self.maxNetworkAttempts else { return false }
        self[keyPath: slot] = Task {
            if await Connectivity.isOnline() {
                let attempt = (self.networkAttempts[entry.id] ?? 0) + 1
                self.networkAttempts[entry.id] = attempt
                let delay = Self.networkRetryDelays[min(attempt - 1, Self.networkRetryDelays.count - 1)]
                self.metrics.recordQueueEvent("Network error on \(entry.videoID); retry \(attempt) in \(delay)")
                try? await Task.sleep(for: delay)
            } else {
                self.metrics.recordQueueEvent("Offline; \(entry.videoID) waits for the network")
                if entry.id == self.currentEntry?.id { self.statusNote = "Waiting for network…" }
                await Connectivity.waitUntilOnline()
            }
            guard !Task.isCancelled else { return }
            self.statusNote = nil
            action()
        }
        return true
    }

    private static func kind(of error: any Error) -> FailureKind {
        if error is TimeoutError { return .network }
        if let resolverError = error as? ResolverError {
            switch resolverError {
            case .refused(.botCheck, _, _): return .botCheck
            case .refused: return .permanent
            case .backingOff: return .backingOff
            case .failed, .noPlayableAudio: return .other
            }
        }
        var nsError: NSError? = error as NSError
        while let current = nsError {
            if current.domain == NSURLErrorDomain { return .network }
            nsError = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return .other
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
        if let position = resumeAt.removeValue(forKey: entryID) {
            player.seek(to: position)
            metrics.recordQueueEvent(String(format: "Resuming %@ at %.0f s", queue[index].videoID, position.seconds))
        }
        if state != .paused { state = .buffering } else { updateNowPlaying() }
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

        if let stop = stopAfterCurrent {
            stopAfterCurrent = nil
            previousEnded = nil
            switch stop {
            case .botCheck:
                failForBackoff()
            case let .skipLimit(message):
                clearPlayer()
                fail(message, nil)
            }
            return
        }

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
        if queue[next].status == .preparing {
            startNextWhenReady = true
        } else {
            // Waiting, or retries used up: try now (start rules apply from here).
            prepareTask?.cancel()
            startEntry(next, userInitiated: false)
        }
    }

    private func itemFailed(_ item: AVPlayerItem, title: String, error: (any Error)?) {
        guard let entryID = itemEntry[ObjectIdentifier(item)], let index = index(of: entryID) else { return }
        let entry = queue[index]
        streamCache[entry.videoID] = nil
        let failure = error ?? ResolverError.failed(title, reports: [])
        metrics.recordQueueEvent("\(entry.videoID) item failed: \(Self.shortReason(failure))")

        guard player.currentItem === item else {
            // The prepared next song failed while loading: drop it and treat it as a failed prepare.
            unregister(item)
            player.remove(item)
            queue[index].status = .preparing
            prepareFailed(entry, error: failure)
            return
        }

        let position = item.currentTime()
        if position.seconds > 1 { resumeAt[entryID] = position }

        switch Self.kind(of: failure) {
        case .network:
            queue[index].status = .retrying(Self.shortReason(failure))
            state = .resolving
            let scheduled = scheduleNetworkRetry(for: entry, slot: \.loadTask) { [weak self] in
                self?.startEntry(index, userInitiated: entryID == self?.userStartedEntry, fresh: true, keepNext: true)
            }
            if !scheduled { fail(title, failure) }
        default:
            let retries = playbackRetries[entryID] ?? 0
            if retries == 0 {
                playbackRetries[entryID] = 1
                metrics.recordQueueEvent("\(entry.videoID) failed while playing; resolving again")
                startEntry(index, userInitiated: entryID == userStartedEntry, fresh: true, keepNext: true)
            } else if entryID == userStartedEntry {
                fail(title, failure)
            } else if !registerSkip(index, error: failure) {
                moveOn(after: index)
            }
        }
    }

    private func timeControlChanged(_ status: AVPlayer.TimeControlStatus) {
        switch status {
        case .playing:
            watchdog?.cancel()
            let sound = ContinuousClock.now
            if soundStartedAt == nil {
                // A new song makes its first sound.
                soundStartedAt = sound
                skipsInARow = 0
            }
            if let timing = pendingTiming {
                let buffer = trace?.finish(item: player.currentItem)
                trace = nil
                metrics.recordTapToSound(videoID: lastVideoID ?? "?", tap: timing.tap, resolved: timing.resolved,
                                         sound: sound, extract: stream?.timing, buffer: buffer)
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

    // MARK: Resolving

    /// Returns a cached stream if it is far from expiring, otherwise resolves one.
    private func resolve(_ entry: QueueEntry) async throws -> ResolvedStream {
        if let cached = streamCache[entry.videoID],
           let expires = cached.expiresAt, expires.timeIntervalSinceNow > Self.cacheMargin {
            entryStream[entry.id] = cached
            metrics.recordSolve(videoID: entry.videoID, ms: 0, background: isInBackground, timing: nil, note: "cached URL")
            return cached
        }
        if backoff.isActive() && !bypassBackoffOnce {
            throw ResolverError.backingOff(until: backoff.until ?? Date())
        }
        bypassBackoffOnce = false
        if let last = lastExtractionFailure {
            let remaining = Self.failureSpacing - (ContinuousClock.now - last)
            if remaining > .zero { try await Task.sleep(for: remaining) }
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
            networkAttempts[entry.id] = nil
            lastExtractionFailure = nil
            if backoff.level > 0 {
                backoff.succeeded()
                backoff.save()
            }
            metrics.recordResolveOutcome(unavailable: false)
            metrics.recordSolve(videoID: id, ms: (ContinuousClock.now - start).milliseconds,
                                background: background || isInBackground, timing: resolved.timing, note: nil)
            return resolved
        } catch {
            if error is CancellationError { throw error }
            lastExtractionFailure = ContinuousClock.now
            let resolverError = error as? ResolverError
            var note = "failed: \(Self.shortReason(error))"
            if let reports = resolverError?.reports, !reports.isEmpty {
                note += " [" + reports.joined(separator: "; ") + "]"
            }
            metrics.recordSolve(videoID: id, ms: (ContinuousClock.now - start).milliseconds,
                                background: background || isInBackground, timing: nil, note: note)
            if resolverError?.refusal == .unavailable, case let .refused(_, reason, reports)? = resolverError {
                metrics.recordUnavailable(Self.describeForLog(entry), reason: reason, reports: reports)
            } else {
                metrics.recordResolveOutcome(unavailable: false)
            }
            throw error
        }
    }

    private static func describeForLog(_ entry: QueueEntry) -> String {
        var parts = [entry.videoID]
        if let song = entry.song {
            parts.append("\"\(song.title)\" by \(song.artist)")
            if let album = song.album { parts.append("album \"\(album)\"") }
            if let duration = song.duration { parts.append(duration) }
        }
        if let query = entry.query {
            parts.append("search \"\(query)\"" + (entry.position.map { " #\($0)" } ?? ""))
        }
        return parts.joined(separator: ", ")
    }

    // MARK: Items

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
        statusNote = nil
        retryAvailableAt = nil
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
        updateNowPlaying()
    }

    private func activateSession() {
        do {
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            metrics.audioSessionError = "setActive: \(error.localizedDescription)"
        }
    }

    private static func clock(_ date: Date?) -> String {
        date?.formatted(date: .omitted, time: .shortened) ?? "?"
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
        if let resolverError = error as? ResolverError, !resolverError.reports.isEmpty {
            lines.append("What each client said:")
            lines.append(contentsOf: resolverError.reports)
        }
        lines.append(String(reflecting: error))
        return lines.joined(separator: "\n")
    }
}
