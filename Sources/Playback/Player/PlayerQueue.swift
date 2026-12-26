import AVFoundation
import Foundation

/// The queue: order, repeat, changes by the person, and saving it.
extension Player {
    // MARK: Queue (0.13.0): order, repeat, links ahead, autoplay, saving

    /// Called whenever `currentIndex` is set: history, autoplay refill, saving.
    func currentChanged() {
        let id = currentEntry?.id
        guard id != lastCurrentID else { return }
        if let old = lastCurrentID, !goingBack, !restoring, queue.contains(where: { $0.id == old }) {
            playedHistory.append(old)
            if playedHistory.count > QueueValues.Engine.historyLimit { playedHistory.removeFirst() }
        }
        goingBack = false
        lastCurrentID = id
        guard !restoring else { return }
        checkAutoplayRefill()
        queueChanged()
    }

    /// Something about the queue changed: lock screen info, debug lines, save soon.
    func queueChanged() {
        guard !restoring else { return }
        refreshDebugLines()
        updateNowPlaying()
        scheduleSave()
    }

    func refreshDebugLines() {
        let index = currentIndex.map { "\($0)" } ?? "-"
        let contextText = context.map { "\($0.name) (\($0.kind.rawValue))" } ?? "none"
        queueDebugLine = "Queue: \(queue.count) items, index \(index), shuffle \(shuffle ? "on" : "off"), repeat \(repeatMode.rawValue), context \(contextText), history \(playedHistory.count)"
        let rest = upcoming
        let ready = rest.filter { $0.source == .autoplay }.count
        let prepared = rest.filter { hasFreshLink($0.videoID) }.count
        var line = "Autoplay: \(ready) ready, \(prepared) urls prepared"
        if context != nil {
            var notes: [String] = []
            if radioTask != nil { notes.append("fetching") }
            if !radioBuffer.isEmpty { notes.append("\(radioBuffer.count) buffered") }
            if radioStarted { notes.append("\(radioPools.reduce(0) { $0 + $1.count }) more in \(radioPools.count) radios") }
            if let radioFailure { notes.append("failed: \(radioFailure)" + (radioRetryPending ? ", retry at half" : "")) }
            if repeatMode == .all { notes.append("refill off (repeat all)") }
            if !notes.isEmpty { line += " (" + notes.joined(separator: ", ") + ")" }
        }
        autoplayDebugLine = line
    }

    /// The player pauses at an item's end when nothing is queued after it (end of queue, repeat one),
    /// so the song stays loaded; otherwise it advances to the queued next song.
    func updateActionAtEnd() {
        let queuedNext = player.items().count > 1
        player.actionAtItemEnd = (repeatMode == .one || !queuedNext || sleepChoice == .endOfTrack) ? .pause : .advance
    }

    /// The play order or repeat changed: drop a queued next song that is no longer next, and prepare again.
    func resyncNext() {
        guard !startNextWhenReady, let current = currentIndex else { return }
        let next = nextPlayableIndex(after: current)
        let expected = (repeatMode == .one || stopAfterCurrent != nil || next == current) ? nil : next.map { queue[$0].id }
        for item in player.items() where item !== player.currentItem {
            let id = itemEntry[ObjectIdentifier(item)]
            guard id != expected else { continue }
            if let id, let i = index(of: id), queue[i].status == .ready { queue[i].status = .waiting }
            unregister(item)
            player.remove(item)
        }
        // A prepare that was running for another song: its link stays cached.
        if prepareTask != nil {
            prepareTask?.cancel()
            prepareTask = nil
        }
        for i in queue.indices where i != current && queue[i].status == .preparing { queue[i].status = .waiting }
        updateActionAtEnd()
        if soundStartedAt != nil { prepareNext() } else { needsPrepareNext = true }
    }

    /// Plays the ended `item` again from 0 (repeat one; repeat all with one song).
    func replay(_ item: AVPlayerItem, index: Int, reason: String) {
        previousEnded = nil
        queue[index].status = .playing
        metrics.recordQueueEvent("Replaying \(queue[index].videoID) (\(reason))")
        guard player.currentItem === item else {
            startEntry(index, userInitiated: false)
            return
        }
        state = .buffering
        player.seek(to: .zero) { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.player.play() } }
        }
        startWatchdog()
    }

    // MARK: Links ahead

    /// Resolves links for the songs after the next one (the next one is `prepareNext`'s), up to
    /// `linksAhead` songs in all, one extraction at a time. Autoplay queues only; lists prepare the
    /// next song at first sound as before.
    func prefetchAhead() {
        guard context?.kind == .single else { return }
        guard prefetchTask == nil else {
            prefetchAgain = true
            return
        }
        prefetchTask = Task { [weak self] in
            guard let self else { return }
            repeat {
                self.prefetchAgain = false
                while let entry = self.nextPrefetchTarget() {
                    await self.loadTask?.value
                    await self.prepareTask?.value
                    if Task.isCancelled { break }
                    // The queue may have moved on while waiting: pick the target again.
                    if self.nextPrefetchTarget()?.id != entry.id { continue }
                    do {
                        _ = try await self.resolve(entry)
                        self.metrics.recordQueueEvent("Link ahead ready: \(entry.videoID)")
                    } catch is CancellationError {
                        break
                    } catch {
                        self.prefetchFailed.insert(entry.videoID)
                        self.metrics.recordQueueEvent("Link ahead for \(entry.videoID) failed: \(Self.shortReason(error))")
                        if case .botCheck = Self.kind(of: error) {
                            self.botCheckHit(error)
                            self.prefetchTask = nil
                            return
                        }
                        if case .backingOff = Self.kind(of: error) { break }
                    }
                    self.refreshDebugLines()
                }
            } while self.prefetchAgain && !Task.isCancelled
            self.prefetchTask = nil
            self.refreshDebugLines()
        }
    }

    /// The first song in the links-ahead window that has no fresh link and isn't being prepared.
    private func nextPrefetchTarget() -> QueueEntry? {
        guard context?.kind == .single, stopAfterCurrent == nil, !backoff.isActive(), !OfflineMode.shared.isOn,
              let current = currentIndex else { return nil }
        var index = current
        var seen: Set<Int> = [current]
        for step in 0..<QueueValues.Engine.linksAhead {
            guard let next = nextPlayableIndex(after: index), seen.insert(next).inserted else { return nil }
            index = next
            let entry = queue[next]
            // The next song itself is prepareNext's (unless repeat one keeps it out of the player).
            if step == 0 && repeatMode != .one { continue }
            switch entry.status {
            case .waiting, .played: break
            default: continue
            }
            if hasFreshLink(entry.videoID) || prefetchFailed.contains(entry.videoID) { continue }
            return entry
        }
        return nil
    }

    // MARK: Periodic work (every 5 s while the player's time moves)

    func periodicTick() {
        guard state == .playing else { return }
        savePosition()
        devices?.savePlaceIfDue()
        readPair()
        prepareCrossfade()
        // A restored list may already be near its end.
        if radioSeed == nil { checkAutoplayRefill() }
        if radioRetryPending, let seed = radioSeed, currentEntry?.videoID == seed,
           let duration = currentDuration, duration > 0, elapsedSeconds >= duration / 2 {
            radioRetryPending = false
            radioRetryUsed = true
            metrics.recordQueueEvent("Autoplay: retrying the request for \(seed) (half played)")
            fetchRadio()
        }
    }

    // MARK: Saving

    private func snapshot() -> QueueStore.Saved? {
        guard let context, !queue.isEmpty else { return nil }
        let byID = Dictionary(uniqueKeysWithValues: queue.map { ($0.id, $0) })
        let entries = originalOrder.compactMap { byID[$0] }.map {
            QueueStore.Entry(id: $0.id, videoID: $0.videoID, song: $0.song, source: $0.source, query: $0.query, position: $0.position)
        }
        let radio = radioSeed.map {
            QueueStore.Radio(seed: $0, started: radioStarted, continuation: radioContinuation, buffer: radioBuffer,
                             source: radioSource, pools: radioPools)
        }
        return QueueStore.Saved(context: context, entries: entries, playOrder: queue.map(\.id),
                                currentID: currentEntry?.id, history: playedHistory, position: elapsedSeconds,
                                shuffle: shuffle, repeatMode: repeatMode, radio: radio, start: devices?.start)
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        guard !restoring else { return }
        if let saved = snapshot() {
            store.save(saved) { [weak self] error in
                Task { @MainActor [weak self] in self?.metrics.recordQueueEvent("Saving queue.json failed: \(error)") }
            }
        }
        savePosition()
    }

    /// Signed out (0.54.0): nothing plays, and nothing is left to play.
    func removeEverything() {
        devices?.forget()
        away = nil
        if sleepChoice != nil { clearSleepTimer(reason: "signed out") }
        loggedPlay = nil
        heardSince = nil
        clearPlayer()
        stopRadio()
        offlineCheck?.cancel()
        saveWait?.cancel()
        currentIndex = nil
        queue = []
        originalOrder = []
        playedHistory = []
        lastCurrentID = nil
        historyRecordedEntry = nil
        keptStart = nil
        context = nil
        shuffle = false
        repeatMode = .off
        stream = nil
        currentDuration = nil
        restoredPosition = nil
        waitsForNetwork = false
        state = .idle
        saveTask?.cancel()
        saveTask = nil
        store.remove()
        refreshDebugLines()
    }

    /// The position alone, in a small file, so the whole queue isn't rewritten every 5 s.
    func savePosition() {
        guard !restoring, let id = currentEntry?.id else { return }
        store.savePosition(.init(currentID: id, position: elapsedSeconds))
    }

    /// Loads queue.json: the last song is shown paused and is resolved only when play is pressed.
    func restore() {
        let loaded = store.load()
        guard let saved = loaded.saved else {
            if let problem = loaded.problem { metrics.recordQueueEvent("Queue not restored: \(problem)") }
            refreshDebugLines()
            return
        }
        restoring = true
        defer {
            restoring = false
            refreshDebugLines()
        }
        let entries = saved.entries.map {
            QueueEntry(id: $0.id, videoID: $0.videoID, song: $0.song, query: $0.query, position: $0.position, source: $0.source)
        }
        let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var order = saved.playOrder.compactMap { byID[$0] }
        if order.count != entries.count { order = entries } // inconsistent file: original order
        context = saved.context
        // From before 0.59.0: it counts from when it was played last.
        keptStart = saved.start ?? loaded.writtenAt.map { QueueStart(device: "", started: Int($0.timeIntervalSince1970 * 1000)) }
        shuffle = saved.shuffle
        repeatMode = saved.repeatMode
        originalOrder = entries.map(\.id)
        queue = order
        playedHistory = saved.history.filter { byID[$0] != nil }
        if let radio = saved.radio {
            radioSeed = radio.seed
            radioStarted = radio.started
            radioContinuation = radio.continuation
            radioBuffer = radio.buffer
            radioSource = radio.source
            radioPools = radio.pools ?? []
            radioAsked = Set([radio.seed, radio.source].compactMap { $0 })
        }
        guard let currentID = saved.currentID, let index = index(of: currentID) else { return }
        currentIndex = index
        lastCurrentID = currentID
        var position = saved.position
        if let sidecar = loaded.position, sidecar.currentID == currentID { position = sidecar.position }
        restoredPosition = max(position, 0)
        if position > 1 { resumeAt[currentID] = CMTime(seconds: position, preferredTimescale: 1000) }
        currentDuration = queue[index].song?.durationSeconds
        pausedOnPurpose = true
        state = .paused
        metrics.recordQueueEvent(String(format: "Queue restored: %d songs, %@ at %.0f s, paused", queue.count, queue[index].videoID, position))
    }

    // MARK: Queue edits (0.14.0): Add to Queue, drag, Move up, Remove, tap a row

    /// Repeat all: the queue shows the start of the list after the last song (Nikola, 16 Dec).
    private var shownWraps: Bool { repeatMode == .all }

    /// The songs after the playing one, in the order they will play: what the queue lists.
    /// Lists: the list from the next song on; added songs right after the playing one; shuffle: the
    /// stored shuffled order. With repeat all, the songs before the playing one follow at the end.
    var shownUpcoming: [QueueEntry] {
        guard let current = currentIndex, queue.indices.contains(current) else { return [] }
        let after = queue[(current + 1)...]
        return shownWraps ? Array(after) + queue[..<current] : Array(after)
    }

    /// What the queue lists. During a mix the old song is still the playing one, so the new one stays on top,
    /// where it can't be moved or removed any more.
    var listedUpcoming: [QueueEntry] {
        guard let mixing, let current = currentEntry else { return shownUpcoming }
        return [current] + shownUpcoming.filter { $0.id != mixing.entry.id }
    }

    /// Add to Queue: `songs` play right after the playing song (after songs added before), in this
    /// order, tagged userAdded; then the queue continues where it was. Nothing in the queue: they
    /// start like Play (in order, shuffle off).
    func addToQueue(_ songs: [Song], from name: String) {
        guard !songs.isEmpty else { return }
        if devices?.passes(.add, songs: songs) == true { return }
        guard let current = currentEntry else {
            metrics.recordQueueEvent("Add to Queue (\(name)): queue empty, playing the \(songs.count) songs")
            playAll(songs, shuffled: false, context: name)
            return
        }
        let added = songs.map { QueueEntry(videoID: $0.videoID, song: $0, query: nil, position: nil, source: .userAdded) }
        let byID = Dictionary(uniqueKeysWithValues: (queue + added).map { ($0.id, $0) })
        let isAdded = { (id: UUID) in byID[id]?.source == .userAdded }
        let ids = added.map(\.id)
        let order = QueueOrdering.insertUserAdded(ids, into: queue.map(\.id), after: current.id, isUserAdded: isAdded)
        if shuffle {
            originalOrder = QueueOrdering.insertUserAdded(ids, into: originalOrder, after: current.id, isUserAdded: isAdded)
        }
        applyOrder(order, byID: byID, syncOriginal: !shuffle,
                   log: "Add to Queue (\(name)): +\(songs.count) songs after \(current.videoID)")
    }

    /// Drag in the queue: `id` goes to position `to` of `shownUpcoming`. The source tag stays.
    /// Shuffle off: the list order changes too; shuffle on: only the shuffled order (lost when
    /// shuffle goes off, Nikola approved).
    func moveUpcoming(_ id: UUID, to: Int) {
        guard let current = currentIndex,
              let order = QueueOrdering.move(id, to: to, order: queue.map(\.id), current: current, wrap: shownWraps) else { return }
        // The other device's answer has the same order.
        _ = devices?.passes(.move, entry: id, place: to)
        let name = queue.first { $0.id == id }?.videoID ?? "?"
        applyOrder(order, byID: Dictionary(uniqueKeysWithValues: queue.map { ($0.id, $0) }), syncOriginal: !shuffle,
                   log: "Queue: moved \(name) to place \(to + 1)")
    }

    /// Swipe in the queue: the songs leave the queue (never the playing song).
    func remove(_ ids: Set<UUID>) {
        for id in ids where devices?.passes(.remove, entry: id) != true { break }
        takeOut(ids)
    }

    func takeOut(_ ids: Set<UUID>) {
        guard let current = currentIndex, !ids.isEmpty else { return }
        let result = QueueOrdering.remove(ids, order: queue.map(\.id), current: current)
        let removed = queue.count - result.order.count
        applyOrder(result.order, byID: Dictionary(uniqueKeysWithValues: queue.map { ($0.id, $0) }), syncOriginal: false,
                   log: "Queue: removed \(removed) songs")
    }

    /// Clear (0.36.0): every song still to play leaves; the playing one goes on. With autoplay on,
    /// other similar songs fill the queue again.
    func clearQueue() {
        let shown = shownUpcoming
        guard let current = currentEntry, !shown.isEmpty else { return }
        if devices?.passes(.clear) == true { return takeOut(Set(shown.map(\.id))) }
        let exhausted = radioStarted && radioBuffer.isEmpty && radioEmptyRounds >= 3 && current.videoID != radioSeed
        if radioTask == nil, exhausted || !radioStarted {
            // This radio has nothing more, or never came: the next one starts from the playing song.
            stopRadio()
        }
        radioDismissed.formUnion(shown.map(\.videoID))
        metrics.recordQueueEvent("Queue: cleared")
        takeOut(Set(shown.map(\.id)))
    }

    /// Tapping a row in the queue: plays that song and keeps the queue; added songs that would
    /// be skipped move to right after it. A dimmed one (no internet, not on the phone) does nothing.
    func playFromQueue(_ id: UUID) {
        if mixing != nil, id == currentEntry?.id { return next() }
        guard let current = currentIndex, let tapped = queue.first(where: { $0.id == id }),
              OfflineMode.shared.canPlay(tapped.videoID) || away != nil else { return }
        if devices?.passes(.jump, entry: id) == true { return }
        let byID = Dictionary(uniqueKeysWithValues: queue.map { ($0.id, $0) })
        let isAdded = { (id: UUID) in byID[id]?.source == .userAdded }
        guard let order = QueueOrdering.jump(to: id, order: queue.map(\.id), current: current, wrap: shownWraps,
                                             isUserAdded: isAdded) else { return }
        queue = order.compactMap { byID[$0] }
        // The playing song keeps its index (QueueOrdering.rebuild).
        if !shuffle { originalOrder = queue.map(\.id) }
        guard let target = index(of: id) else { return }
        metrics.recordQueueEvent("Queue: tapped \(queue[target].videoID)")
        startEntry(target, userInitiated: true)
        queueChanged()
    }

    /// Puts the new play order in place and keeps everything that depends on it in step: the song
    /// loaded after the current one, links ahead, autoplay refill (below ~12), lock screen, queue.json.
    /// `syncOriginal`: shuffle is off, so the list order is the play order.
    private func applyOrder(_ ids: [UUID], byID: [UUID: QueueEntry], syncOriginal: Bool, log: String) {
        let currentID = currentEntry?.id
        queue = ids.compactMap { byID[$0] }
        if syncOriginal {
            originalOrder = queue.map(\.id)
        } else {
            let present = Set(ids)
            originalOrder = originalOrder.filter { present.contains($0) }
        }
        if let currentID { currentIndex = index(of: currentID) }
        metrics.recordQueueEvent(log)
        resyncNext()
        checkAutoplayRefill()
        queueChanged()
    }
}
