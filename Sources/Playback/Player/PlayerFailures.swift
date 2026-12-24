import Foundation

/// What happens when a song can't play, and without internet.
extension Player {
    // MARK: Failure policies

    /// Marks `queue[index]` skipped. Returns true if that hit the skip limit (and stopped).
    @discardableResult
    func registerSkip(_ index: Int, error: any Error) -> Bool {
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
    func botCheckHit(_ error: any Error) {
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
            updateActionAtEnd()
        } else {
            failForBackoff(reason: reason)
        }
    }

    /// The Retry button comes back by itself when YouTube's pause is over.
    private func enableRetryAfterBackoff() {
        guard let until = retryAvailableAt else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(until.timeIntervalSinceNow, 0)))
            guard let self, self.state == .failed, self.retryAvailableAt == until else { return }
            self.canRetry = true
        }
    }

    func failForBackoff(reason: String? = nil) {
        clearPlayer()
        state = .failed
        let until = Self.clock(backoff.until)
        var text = "YouTube asked to confirm that this isn't a bot"
        if let reason { text += " (\"\(reason)\")" }
        text += ". To avoid making it worse, the app won't contact YouTube until \(until)."
        if backoff.manualRetryAvailable {
            text += " You can try once before then with Retry."
        }
        lastErrorText = Self.clock(Date()) + " " + text
        failure = .paused(until: until)
        canRetry = backoff.manualRetryAvailable
        retryAvailableAt = backoff.until
        enableRetryAfterBackoff()
        waitsForNetwork = false
        updateNowPlaying()
    }

    /// Waits for the network (or a delay, if online) and runs `action`. Offline waits
    /// don't count as attempts. Returns false if the attempts are used up.
    func scheduleNetworkRetry(for entry: QueueEntry,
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
                if entry.id == self.currentEntry?.id { self.waitsForNetwork = true }
                await Connectivity.waitUntilOnline()
            }
            guard !Task.isCancelled else { return }
            self.waitsForNetwork = false
            action()
        }
        return true
    }

    static let refusedCode = -12660

    /// YouTube refused the link (HTTP 403, CoreMedia -12660), wherever it sits in the error chain.
    static func isRefusedLink(_ error: any Error) -> Bool {
        var current: NSError? = error as NSError
        while let e = current {
            if e.domain == "CoreMediaErrorDomain" && e.code == refusedCode { return true }
            current = e.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }

    static func kind(of error: any Error) -> FailureKind {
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

    static func problem(of error: (any Error)?) -> PlaybackProblem {
        guard let error else { return .other }
        let refusal = (error as? ResolverError)?.refusal
        return .from(ageRestricted: refusal == .ageRestricted, unavailable: refusal == .unavailable,
                     isNetwork: !(error is TimeoutError) && !isRefusedLink(error) && kind(of: error) == .network)
    }

    // MARK: Without internet (0.43.0)

    /// With internet always; without: on the phone, or already loaded to its end.
    func canPlayNow(_ entry: QueueEntry) -> Bool {
        OfflineMode.shared.canPlay(entry.videoID) || isLoadedWhole(entry)
    }

    private func isLoadedWhole(_ entry: QueueEntry) -> Bool {
        guard let item = player.items().first(where: { itemEntry[ObjectIdentifier($0)] == entry.id }),
              let length = entryDuration[entry.id]?.seconds else { return false }
        let start = item === player.currentItem ? item.currentTime() : .zero
        let loaded = item.loadedTimeRanges.map(\.timeRangeValue).first { $0.containsTime(start) }
        return loaded.map { $0.end.seconds >= length - 1 } ?? false
    }

    /// 5 s without internet, or it is back: the song after the current one may be another one now.
    func internetChanged() {
        metrics.recordQueueEvent(OfflineMode.shared.playable.map { "No internet: \($0.count) songs on the phone can play" }
            ?? "Internet is back")
        prefetchFailed = []
        aheadFailed = []
        LinksAhead.shared.check()
        goOnWithoutInternet()
        resyncNext()
        updateNowPlaying()
    }

    /// The song loads or waits while there is no internet: give it a moment, then go on.
    func checkOfflineLater() {
        offlineCheck?.cancel()
        offlineCheck = nil
        guard OfflineMode.shared.isOn, state == .resolving || state == .buffering else { return }
        offlineCheck = Task { [weak self] in
            try? await Task.sleep(for: Self.offlineCheckDelay)
            guard !Task.isCancelled else { return }
            self?.goOnWithoutInternet()
        }
    }

    /// The current song can't start or go on without internet: the next one on the phone plays. A song
    /// that was tapped waits, and so does everything when no such song is left.
    private func goOnWithoutInternet() {
        guard OfflineMode.shared.isOn, state == .resolving || state == .buffering,
              repeatMode != .one, stopAfterCurrent == nil, sleepChoice != .endOfTrack,
              let current = currentIndex else { return }
        let entry = queue[current]
        let wasTapped = entry.id == userStartedEntry && entry.id != buttonStartedEntry
        let hasStarted = soundStartedAt != nil || resumeAt[entry.id] != nil
        guard !SavedSongs.shared.has(entry.videoID), !isLoadedWhole(entry), hasStarted || !wasTapped,
              let next = nextPlayableIndex(after: current), next != current, canPlayNow(queue[next]) else { return }
        metrics.recordQueueEvent("No internet: \(entry.videoID) can't play, going to \(queue[next].videoID)")
        resumeAt[entry.id] = nil
        startEntry(next, userInitiated: false)
    }

    /// A saved song that doesn't play.
    func removeSaved(_ videoID: String) {
        SavedSongs.shared.remove(videoID)
        OfflineMode.shared.savedSongsChanged()
    }
}
