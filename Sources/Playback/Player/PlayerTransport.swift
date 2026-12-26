import AVFoundation
import Foundation

/// Play, pause, next, previous and the place in the song; also from the lock screen.
extension Player {
    // MARK: Controls

    /// Plays a list (Liked songs): the queue is the whole list, starting at `songs[index]`; autoplay
    /// adds similar songs near its end (0.36.0).
    /// `shuffle`: nil keeps the current shuffle setting. With shuffle on, the start song plays first
    /// and the rest follow in a random order.
    func playList(_ songs: [Song], startAt index: Int, context name: String, shuffle: Bool? = nil) {
        guard songs.indices.contains(index) else { return }
        let entries = songs.enumerated().map { i, song in
            QueueEntry(videoID: song.videoID, song: song, query: nil, position: i + 1, source: .list)
        }
        if let shuffle { self.shuffle = shuffle }
        replaceQueue(with: entries, startAt: index, context: QueueContext(kind: .list, name: name))
    }

    /// The Play and Shuffle buttons: from the first song, or from a random one. Without internet from
    /// one that is on the phone, if any is (0.43.0).
    func playAll(_ songs: [Song], shuffled: Bool, context name: String) {
        let offline = OfflineMode.shared
        let playable = offline.isOn ? songs.indices.filter { offline.canPlay(songs[$0].videoID) } : []
        let choices = playable.isEmpty ? Array(songs.indices) : playable
        guard let start = shuffled ? choices.randomElement() : choices.first else { return }
        playList(songs, startAt: start, context: name, shuffle: shuffled)
        buttonStartedEntry = currentEntry?.id
    }

    /// Plays one song from Search or Home; autoplay adds the song's radio after it.
    /// `recordAtTap`: the song goes into the play history now (Search taps, Nikola 15 Dec), and the
    /// first-sound rule skips it so it isn't counted twice. Other callers keep the first-sound rule.
    func playSingle(_ song: Song, context name: String, query: String? = nil, recordAtTap: Bool = false) {
        let entry = QueueEntry(videoID: song.videoID, song: song, query: query, position: nil, source: .list)
        replaceQueue(with: [entry], startAt: 0, context: QueueContext(kind: .single, name: name), seed: song.videoID)
        fetchRadio()
        // Another device plays it, and notes it.
        if recordAtTap, away == nil, let entry = queue.first, let song = entry.song {
            historyRecordedEntry = entry.id
            if let history {
                history.record(song)
                startLoggedPlay(song, log: history.log)
                metrics.recordQueueEvent("History: recorded \(song.videoID) at the tap (Search)")
            } else {
                metrics.recordQueueEvent("History: not recorded \(song.videoID): no history store")
            }
        }
    }

    /// Debug: play one bare video ID.
    func play(videoID: String) {
        let id = videoID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, away == nil else { return }
        replaceQueue(with: [QueueEntry(videoID: id, song: nil, query: nil, position: nil)], startAt: 0,
                     context: QueueContext(kind: .single, name: QueueContext.debug), seed: id)
        fetchRadio()
    }

    /// Shuffle on: everything except the current song gets a random order once (Fisher-Yates, Swift's
    /// `shuffled()`), the current song first and the user-added songs still to play right after it in
    /// their order. Shuffle off: back to the original order, continuing from the current song's place
    /// in it, with the user-added songs still to play right after it (`QueueOrdering`, 0.14.0).
    func toggleShuffle() {
        shuffle.toggle()
        if devices?.passes(.shuffle) == true { return }
        if let current = currentIndex, queue.count > 1 {
            let currentID = queue[current].id
            let byID = Dictionary(uniqueKeysWithValues: queue.map { ($0.id, $0) })
            let isAdded = { (id: UUID) in byID[id]?.source == .userAdded }
            let isList = context?.kind == .list
            let ids = queue.map(\.id)
            if shuffle {
                queue = QueueOrdering.shuffleOn(order: ids, current: current, isUserAdded: isAdded) { rest in
                    // A list's own songs stay before the similar ones.
                    isList ? QueueOrdering.listFirst(rest.shuffled()) { byID[$0]?.source == .autoplay } : rest.shuffled()
                }
                    .compactMap { byID[$0] }
            } else {
                let order = QueueOrdering.shuffleOff(order: ids, current: current, original: originalOrder, isUserAdded: isAdded)
                queue = order.compactMap { byID[$0] }
                originalOrder = queue.map(\.id)
            }
            currentIndex = index(of: currentID)
            resyncNext()
        }
        metrics.recordQueueEvent("Shuffle \(shuffle ? "on" : "off")")
        queueChanged()
    }

    /// Off -> all -> one -> off. Repeat one keeps the next song out of the player (links are still
    /// prepared); repeat all wraps to the start and stops autoplay refills.
    func cycleRepeat() {
        repeatMode = repeatMode.next
        if devices?.passes(.repeats) == true { return }
        metrics.recordQueueEvent("Repeat \(repeatMode.rawValue)")
        // A repeated list is only the list.
        if repeatMode == .all, context?.kind == .list { withdrawAutoplay() }
        resyncNext()
        checkAutoplayRefill()
        queueChanged()
    }

    /// Whether Retry should be offered at `date`.
    func retryEnabled(at date: Date) -> Bool {
        if let until = retryAvailableAt, until <= date { return true }
        return canRetry
    }

    func retry() {
        if devices?.passes(.retry) == true { return }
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

    /// The play / pause button everywhere: with a problem it is Retry.
    func playPauseTapped() {
        if problem != nil { retry() } else { togglePause() }
    }

    func updateLoadingSign() {
        guard shownState == .resolving || shownState == .buffering else {
            loadingSignTask?.cancel()
            loadingSignTask = nil
            if showsLoading { showsLoading = false }
            return
        }
        guard loadingSignTask == nil else { return }
        loadingSignTask = Task { [weak self] in
            try? await Task.sleep(for: Self.loadingSignDelay)
            guard !Task.isCancelled else { return }
            self?.showsLoading = true
        }
    }

    func togglePause() {
        if let away {
            _ = devices?.passes(away.isPlaying ? .pause : .play)
            return showAway(position: away.second, isPlaying: !away.isPlaying)
        }
        switch state {
        case .playing, .buffering:
            player.pause()
            watchdog?.cancel()
            state = .paused
            pausedOnPurpose = true
        case .paused:
            resume(source: "user")
        default:
            break
        }
    }

    /// The next song in play order (also with repeat one: only a natural end repeats).
    func next() {
        if devices?.passes(.next) == true { return }
        if mixing != nil {
            // The next song is the one that is coming in: it goes on alone.
            metrics.recordQueueEvent("DJ: Next during the mix")
            stopCrossfade()
            return
        }
        guard let playing = currentIndex, nextPlayableIndex(after: playing) != nil else { return }
        // Can take songs out of the queue.
        logEndedByNext()
        guard let index = currentIndex, let next = nextPlayableIndex(after: index) else { return }
        stopCrossfade()
        if next != index, queue[next].status == .ready, player.items().count > 1 {
            previousEnded = nil
            queue[index].status = .played
            let level = songLevel(of: queue[next])
            if level < evenNow { setEvenNow(level) }
            player.advanceToNextItem()
        } else {
            startEntry(next, userInitiated: true)
            buttonStartedEntry = queue[next].id
        }
    }

    /// Current position in seconds. Not observed: the Now Playing screen polls it while visible.
    var elapsedSeconds: Double {
        guard player.currentItem != nil else { return restoredPosition ?? 0 }
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? max(seconds, 0) : 0
    }

    /// Where the shown song is.
    var shownElapsed: Double {
        if let away { return away.second }
        guard mixing != nil, let seconds = tail?.player.currentTime().seconds else { return elapsedSeconds }
        return seconds.isFinite ? max(seconds, 0) : 0
    }

    /// For the progress bar (0.39.0): a song that continues somewhere shows that place from the start, not
    /// 0:00 until the player has got there.
    var shownSeconds: Double {
        away == nil && !isSounding ? currentSeconds : shownElapsed
    }

    /// Where the current song is, or goes on as soon as it is loaded.
    var currentSeconds: Double {
        guard state != .playing, let id = currentEntry?.id,
              let place = resumeAt[id] ?? (continueAt?.entryID == id ? continueAt?.position : nil) else { return elapsedSeconds }
        return max(elapsedSeconds, place.seconds)
    }

    /// Restarts the song if it's past 3 s, otherwise goes back one: in shuffle mode through the songs
    /// that really played (history), otherwise the song before in the order. Without internet to one
    /// that is on the phone.
    func previous() {
        if devices?.passes(.previous) == true { return }
        if goBack(to: 0) { return }
        guard let index = currentIndex else { return }
        if elapsedSeconds > QueueValues.Engine.previousRestartAfter {
            _ = seek(to: 0)
            return
        }
        if shuffle {
            while let id = playedHistory.popLast() {
                if let i = self.index(of: id), i != index, !queue[i].isSkipped, canPlayNow(queue[i]) {
                    goingBack = true
                    startEntry(i, userInitiated: true)
                    return
                }
            }
            _ = seek(to: 0)
            return
        }
        if let previous = queue.indices[..<index].last(where: { !queue[$0].isSkipped && canPlayNow(queue[$0]) }) {
            goingBack = true
            startEntry(previous, userInitiated: true)
        } else {
            _ = seek(to: 0)
        }
    }

    /// Seeks within the real length (never into AVPlayer's doubled part).
    @discardableResult
    func seek(to seconds: Double) -> Bool {
        if let away {
            let target = away.length > 0 ? min(max(seconds, 0), away.length) : max(seconds, 0)
            _ = devices?.passes(.seek, seconds: target)
            showAway(position: target, isPlaying: away.isPlaying)
            return true
        }
        guard player.currentItem != nil else {
            // Restored after launch and not loaded yet: remember where to start.
            guard restoredPosition != nil, let entry = currentEntry else { return false }
            restoredPosition = max(seconds, 0)
            resumeAt[entry.id] = seconds > 1 ? CMTime(seconds: seconds, preferredTimescale: 1000) : nil
            savePosition()
            return true
        }
        if goBack(to: seconds) { return true }
        stopCrossfade()
        var target = max(seconds, 0)
        if let duration = currentDuration { target = min(target, max(duration - 0.5, 0)) }
        let place = CMTime(seconds: target, preferredTimescale: 1000)
        // Not started yet: it continues here now, not where it was (0.39.0).
        if let id = currentEntry?.id {
            if resumeAt[id] != nil { resumeAt[id] = place }
            if continueAt?.entryID == id { continueAt = (id, place) }
        }
        player.seek(to: place) { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.updateNowPlaying() } }
        }
        return true
    }

    /// During a mix Previous, the progress bar and a tap on the lyrics mean the song that is shown: the mix
    /// ends and that one goes on from there. False without a mix.
    private func goBack(to seconds: Double) -> Bool {
        guard let mixing, let index = index(of: mixing.entry.id) else { return false }
        let id = mixing.entry.id
        let place = min(max(seconds, 0), max((mixing.duration ?? .infinity) - 0.5, 0))
        metrics.recordQueueEvent(String(format: "DJ: back to %@ at %.0f s during the mix", mixing.entry.videoID, place))
        goingBack = true
        if playedHistory.last == id { playedHistory.removeLast() }
        resumeAt[id] = place > 1 ? CMTime(seconds: place, preferredTimescale: 1000) : nil
        startEntry(index, userInitiated: true)
        return true
    }

    // MARK: Remote commands

    func remotePlay() -> Bool {
        // The music comes to this iPhone (0.59.0).
        devices?.fetch() == true || playAgain()
    }

    func playAgain() -> Bool {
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

    func remotePause() -> Bool {
        guard state == .playing || state == .buffering else { return false }
        togglePause()
        return true
    }
}
