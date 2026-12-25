import AVFoundation
import Foundation

/// What the system's player reports, and the seconds heard.
extension Player {
    // MARK: Play log (seconds heard, 0.23.0)

    struct LoggedPlay {
        let id: UUID
        let song: Song
        /// The queue entry it belongs to.
        let entry: UUID?
        let byAutoplay: Bool
        var seconds = 0.0
        var written = 0.0
        var endedByNext = false
    }

    /// A new play: the previous one's time is written first.
    func startLoggedPlay(_ song: Song, log: PlayLog) {
        stopHearing(write: true)
        if let before = loggedPlay, !before.endedByNext, before.seconds >= Double(Taste.countsFrom),
           queue.contains(where: { $0.id == before.entry }) {
            // Heard to the end, or most of it: autoplay may ask for its radio (0.50.0).
            finishedSongs = [before.song] + finishedSongs.filter { $0.videoID != before.song.videoID }.prefix(9)
            artistSkips.heard(SameSong.artistKey(before.song.artist))
        }
        let isTapped = currentEntry.map { $0.id == userStartedEntry && $0.id != buttonStartedEntry } ?? false
        let byAutoplay = currentEntry?.source == .autoplay && !isTapped
        loggedPlay = LoggedPlay(id: log.start(song, byAutoplay: byAutoplay), song: song, entry: currentEntry?.id, byAutoplay: byAutoplay)
    }

    /// Next was pressed: noted with the current play, for an autoplay that learns (0.47.0). Not for a song
    /// that hasn't made a sound yet: the play logged last is another one then.
    func logEndedByNext() {
        guard var play = loggedPlay, play.entry == currentEntry?.id, let log = history?.log else { return }
        let seconds = play.seconds + (heardSince.map { Self.seconds(ContinuousClock.now - $0) } ?? 0)
        log.heard(play.id, seconds: seconds, endedByNext: true)
        history?.onChange?()
        play.written = seconds
        play.endedByNext = true
        loggedPlay = play
        if play.byAutoplay, seconds < Double(Taste.countsFrom) { noteEarlySkip(of: play.song) }
    }

    /// Adds the time since `heardSince` to the current play; `write` also logs the total.
    private func stopHearing(write: Bool) {
        if let since = heardSince, var play = loggedPlay {
            play.seconds += Self.seconds(ContinuousClock.now - since)
            loggedPlay = play
        }
        heardSince = nil
        if write { writeHeard() }
    }

    static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    /// Logs the current play's seconds so far (still playing: counted up to now), unless that
    /// total is already logged (pause events repeat).
    func writeHeard() {
        guard var play = loggedPlay, let log = history?.log else { return }
        var seconds = play.seconds
        if let since = heardSince { seconds += Self.seconds(ContinuousClock.now - since) }
        guard seconds.rounded() != play.written.rounded() else { return }
        log.heard(play.id, seconds: seconds)
        history?.onChange?()
        play.written = seconds
        loggedPlay = play
    }

    func appBecameActive() {
        isInBackground = false
        let song = lastVideoID
        Task {
            await directLinks.warmUp(song: song)
            await self.logDirectNotes()
        }
        Task { await self.tidySavedSongs() }
        aheadFailed = []
        LinksAhead.shared.check()
        updateBackgroundMarker()
        if let end = sleepEndsAt, end <= Date() {
            // The timer's task didn't run (app suspended while paused): nothing to pause.
            clearSleepTimer(reason: "ran out while the app was suspended")
        }
    }

    /// Kept only while playing in the background, so it survives only if the
    /// app is stopped while playing (killed by iOS, or force-quit).
    func updateBackgroundMarker() {
        let playing = state == .playing || state == .buffering || state == .resolving
        if isInBackground && playing {
            if UserDefaults.standard.object(forKey: Self.backgroundMarkerKey) == nil {
                UserDefaults.standard.set(Date(), forKey: Self.backgroundMarkerKey)
            }
            UserDefaults.standard.set(Date(), forKey: Self.lastSeenKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.backgroundMarkerKey)
            UserDefaults.standard.removeObject(forKey: Self.lastSeenKey)
        }
    }

    // MARK: Player events

    func currentItemChanged(_ item: AVPlayerItem?) {
        guard let item, let entryID = itemEntry[ObjectIdentifier(item)], let index = index(of: entryID) else { return }
        if let current = currentIndex, current != index, queue[current].status == .playing {
            queue[current].status = .played
        }
        currentIndex = index
        queue[index].status = .playing
        stream = entryStream[entryID]
        currentDuration = entryDuration[entryID]?.seconds
        soundStartedAt = nil
        restoredPosition = nil
        setEvenLevel(for: queue[index])
        watchEvenEnd(of: item)
        updateActionAtEnd()
        if continueAt?.entryID != entryID { continueAt = nil }
        if let position = resumeAt.removeValue(forKey: entryID) {
            continueAt = (entryID, position)
            player.seek(to: position)
            metrics.recordQueueEvent(String(format: "Resuming %@ at %.0f s", queue[index].videoID, position.seconds))
        }
        if state != .paused { state = .buffering } else { updateNowPlaying() }
        needsPrepareNext = true
        startWatchdog()
    }

    func itemEnded(_ item: AVPlayerItem) {
        guard let entryID = itemEntry[ObjectIdentifier(item)], let index = index(of: entryID) else { return }
        recordLink(item, entryID: entryID, outcome: "ended", failed: false)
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

        // Sleep timer "End of track": pause instead of moving on (also with repeat one/all).
        if sleepChoice == .endOfTrack {
            sleepEndOfTrack(item, index: index)
            return
        }

        // Repeat one: the same song again (the next song is never loaded into the player then).
        if repeatMode == .one {
            replay(item, index: index, reason: "repeat one")
            return
        }

        guard let next = nextPlayableIndex(after: index) else {
            // End of the queue: pause on the last song at 0, still loaded.
            previousEnded = nil
            if player.currentItem === item {
                queue[index].status = .playing
                watchdog?.cancel()
                player.pause()
                player.seek(to: .zero)
                pausedOnPurpose = true
                state = .paused
                metrics.recordQueueEvent("End of queue: paused on \(queue[index].videoID) at 0 s")
            } else {
                state = .idle
            }
            queueChanged()
            return
        }
        if next == index {
            // Repeat all with one playable song.
            replay(item, index: index, reason: "repeat all, one song")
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
                    if !self.pausedOnPurpose { self.player.play() }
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

    func itemFailed(_ item: AVPlayerItem, title: String, error: (any Error)?) {
        guard let entryID = itemEntry[ObjectIdentifier(item)], let index = index(of: entryID) else { return }
        let entry = queue[index]
        streamCache[entry.videoID] = nil
        let failure = error ?? ResolverError.failed(title, reports: [])
        let at = item.currentTime().seconds
        metrics.recordQueueEvent(String(format: "%@ link failed at %.0f s (%@, %@): %@",
                                        entry.videoID, at.isFinite ? at : 0,
                                        player.currentItem === item ? "current, \(state)" : "prepared next",
                                        linkSummary(entry, network: nil), Self.errorDetail(failure)))

        // Another client's link from the same extraction, if this one failed to start or download.
        // Each fallback is used at most once per song, before the existing retries.
        let isCurrent = player.currentItem === item
        // AVPlayer wraps a 403 in NSURLErrorDomain -1, which would look like a network error.
        // A saved song never fails because of the network.
        let kind = Self.isRefusedLink(failure) || entryStream[entryID]?.isSaved == true ? FailureKind.other : Self.kind(of: failure)
        let mayFallBack = kind != .network && !(isCurrent && state == .paused)
            && (isCurrent ? playbackRetries[entryID] == nil : prepareAttempts[entryID] == nil)
        let errorText = Self.errorDetail(failure)
        if entryStream[entryID]?.isSaved == true { removeSaved(entry.videoID) }
        let fellBackTo = mayFallBack ? fallBack(from: entry, reason: errorText, refused: Self.isRefusedLink(failure)) : nil
        recordLink(item, entryID: entryID, outcome: isCurrent ? "failed (\(state))" : "failed while prepared",
                   failed: true, fellBackTo: fellBackTo, error: errorText)

        guard isCurrent else {
            // The prepared next song failed while loading: drop it and treat it as a failed prepare.
            unregister(item)
            player.remove(item)
            updateActionAtEnd()
            queue[index].status = .preparing
            if fellBackTo != nil {
                runPrepare(entry)
            } else {
                prepareFailed(entry, error: failure)
            }
            return
        }

        keepPosition(of: item, entryID: entryID)

        if fellBackTo != nil {
            startEntry(index, userInitiated: entryID == userStartedEntry, keepNext: true, retry: true)
            return
        }

        if state == .paused {
            // Don't contact YouTube while paused: get a new link when the user resumes.
            staleLinks[entryID] = "link failed while paused"
            metrics.recordQueueEvent("\(entry.videoID): a new link will be fetched on resume")
            return
        }

        switch kind {
        case .network:
            queue[index].status = .retrying(Self.shortReason(failure))
            state = .resolving
            let scheduled = scheduleNetworkRetry(for: entry, slot: \.loadTask) { [weak self] in
                self?.startEntry(index, userInitiated: entryID == self?.userStartedEntry, fresh: true, keepNext: true, retry: true)
            }
            if !scheduled { fail(title, failure) }
        default:
            let retries = playbackRetries[entryID] ?? 0
            if retries == 0 {
                playbackRetries[entryID] = 1
                metrics.recordQueueEvent("\(entry.videoID) failed while playing; resolving again (once) and continuing at the same position")
                startEntry(index, userInitiated: entryID == userStartedEntry, fresh: true, keepNext: true, retry: true)
            } else if entryID == userStartedEntry && nextPlayableIndex(after: index).map({ $0 == index }) ?? true {
                fail(title, failure)
            } else if !registerSkip(index, error: failure) {
                moveOn(after: index)
            }
        }
    }

    func timeControlChanged(_ status: AVPlayer.TimeControlStatus) {
        switch status {
        case .playing:
            watchdog?.cancel()
            let sound = ContinuousClock.now
            if soundStartedAt == nil {
                // A new song makes its first sound.
                soundStartedAt = sound
                continueAt = nil
                skipsInARow = 0
                loadRestLater()
                saveLater()
                if stream?.isDirect == true {
                    if let id = lastVideoID { directRetried.remove(id) }
                    Task { await directLinks.linkPlayed() }
                }
                if let entry = currentEntry {
                    if entry.id == historyRecordedEntry {
                        metrics.recordQueueEvent("History: not recorded \(entry.videoID) at first sound: already recorded")
                    } else if let song = entry.song {
                        historyRecordedEntry = entry.id
                        if let history {
                            history.record(song)
                            startLoggedPlay(song, log: history.log)
                            metrics.recordQueueEvent("History: recorded \(entry.videoID) at first sound")
                        } else {
                            metrics.recordQueueEvent("History: not recorded \(entry.videoID): no history store")
                        }
                    } else {
                        metrics.recordQueueEvent("History: not recorded \(entry.videoID): no song details (bare video ID)")
                    }
                }
            }
            if let timing = pendingTiming {
                let buffer = trace?.finish(item: player.currentItem)
                trace = nil
                metrics.recordTapToSound(videoID: lastVideoID ?? "?", tap: timing.tap, resolved: timing.resolved,
                                         sound: sound, extract: stream?.timing, buffer: buffer, attempts: timing.attempts,
                                         isSaved: stream?.isSaved == true)
                tapStart = nil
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
            if loggedPlay != nil, heardSince == nil { heardSince = sound }
            if state != .failed { state = .playing }
            if needsPrepareNext {
                needsPrepareNext = false
                prepareNext()
            }
        case .waitingToPlayAtSpecifiedRate:
            stopHearing(write: false)
            if state == .playing {
                state = .buffering
                startWatchdog()
            }
            if let item = player.currentItem { replaceIfRefused(item) }
        case .paused:
            stopHearing(write: true)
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
}
