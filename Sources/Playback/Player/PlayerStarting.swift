import AVFoundation
import Foundation

/// Starting a song, and getting the next one ready.
extension Player {
    // MARK: Starting songs

    /// Replaces the queue. `entries` are in the original order; with shuffle on the start song comes
    /// first and the rest are shuffled.
    func replaceQueue(with entries: [QueueEntry], startAt start: Int, context: QueueContext, seed: String? = nil) {
        recordCurrentLink(outcome: "stopped (new queue)")
        linksRecorded = []
        stopRadio()
        radioSeed = seed
        playedHistory = []
        lastCurrentID = nil
        restoredPosition = nil
        unloadedReason = nil
        prefetchFailed = []
        self.context = context
        originalOrder = entries.map(\.id)
        var order = entries
        var startIndex = start
        if shuffle && entries.count > 1 {
            var rest = entries
            let first = rest.remove(at: start)
            rest.shuffle()
            order = [first] + rest
            startIndex = 0
        }
        queue = order
        skipsInARow = 0
        stopAfterCurrent = nil
        prepareAttempts = [:]
        networkAttempts = [:]
        playbackRetries = [:]
        silentLinks = [:]
        resumeAt = [:]
        staleLinks = [:]
        entryStream = [:]
        entryDuration = [:]
        metrics.recordQueueEvent("New queue: \(entries.count) songs, \(context.kind.rawValue) \"\(context.name)\", shuffle \(shuffle ? "on" : "off"), repeat \(repeatMode.rawValue)")
        guard away == nil else { return passQueue(startAt: startIndex) }
        startEntry(startIndex, userInitiated: true)
        queueChanged()
    }

    /// Starts `queue[index]` from scratch. With `keepNext`, a prepared next song stays queued.
    /// `retry`: this restarts the same song after a failure, so tap-to-sound keeps counting from the first tap.
    func startEntry(_ index: Int, userInitiated: Bool, fresh: Bool = false, keepNext: Bool = false, retry: Bool = false) {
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
        canRetry = true
        retryAvailableAt = nil
        waitsForNetwork = false
        stream = nil
        currentDuration = nil
        unloadedReason = nil
        cancelSleepFade()
        state = .resolving

        let entry = queue[index]
        var tap = ContinuousClock.now
        if retry, let first = tapStart, first.entryID == entry.id {
            tap = first.at
            tapStart = (entry.id, first.at, first.attempts + 1)
        } else if userInitiated {
            tapStart = (entry.id, tap, 1)
        }
        loadTask = Task {
            async let network = NetworkProbe.describe()
            do {
                let resolved = try await self.resolve(entry, urgent: true)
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
            let attempts = tapStart?.entryID == entry.id ? tapStart?.attempts ?? 1 : 1
            pendingTiming = (tap, ready, attempts)
            if let resolved = entryStream[entry.id] {
                trace = BufferTrace(start: ready, item: item, player: player, network: network ?? "unknown",
                                    stream: StreamURLInfo.describe(resolved.url))
            }
        }
        currentIndex = index
        queue[index].status = .ready
        waitsForNetwork = false
        register(item, for: entry.id)
        setEvenLevel(for: entry, atOnce: true)
        player.insert(item, after: nil)
        if let keptNext, let nextIndex = self.index(of: keptNext.entryID) {
            if player.canInsert(keptNext.item, after: item) {
                register(keptNext.item, for: keptNext.entryID)
                player.insert(keptNext.item, after: item)
            } else {
                queue[nextIndex].status = .waiting
            }
        }
        updateActionAtEnd()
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
                self?.startEntry(index, userInitiated: userStarted, retry: true)
            }
            if !scheduled { fail("Network keeps failing", error) }
        case .permanent, .other:
            if userStarted && nextPlayableIndex(after: index).map({ $0 == index }) ?? true {
                queue[index].status = .skipped(Self.shortReason(error))
                fail("Extraction failed", error)
            } else if !registerSkip(index, error: error) {
                moveOn(after: index)
            }
        }
    }

    /// Starts the next playable song after `index`, or ends the queue.
    func moveOn(after index: Int) {
        if let next = nextPlayableIndex(after: index) {
            startEntry(next, userInitiated: false)
        } else {
            clearPlayer()
            state = .idle
        }
    }

    // MARK: Preparing the next song

    /// Loads the next song into the player (not with repeat one), then resolves links further ahead.
    func prepareNext() {
        defer { prefetchAhead() }
        guard stopAfterCurrent == nil, repeatMode != .one,
              let current = currentIndex, let next = nextPlayableIndex(after: current), next != current else { return }
        switch queue[next].status {
        case .waiting, .played:
            queue[next].status = .preparing
            runPrepare(queue[next])
        default:
            break
        }
    }

    func runPrepare(_ entry: QueueEntry) {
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

    func prepared(_ entry: QueueEntry, stream: ResolvedStream) {
        guard let index = index(of: entry.id) else { return }
        let item = makeItem(stream, for: entry)
        if startNextWhenReady {
            // The current song already ended; nothing is playing. Its ended item may still be in the
            // player (it pauses at the end when nothing is queued), so empty the player first.
            startNextWhenReady = false
            for old in player.items() { unregister(old) }
            player.removeAllItems()
            begin(item, entry: entry, tap: nil, network: nil)
            return
        }
        guard let current = currentIndex, nextPlayableIndex(after: current) == index, index != current,
              repeatMode != .one, stopAfterCurrent == nil else {
            // The order changed meanwhile: the link stays cached for later.
            queue[index].status = .waiting
            return
        }
        queue[index].status = .ready
        register(item, for: entry.id)
        player.insert(item, after: player.items().last)
        updateActionAtEnd()
        refreshDebugLines()
    }

    func prepareFailed(_ entry: QueueEntry, error: any Error) {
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
}
