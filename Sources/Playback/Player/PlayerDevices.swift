import AVFoundation
import Foundation

/// The queue on another of the person's devices (0.59.0): what this iPhone tells it, and what it shows of it. When which happens is
/// `Devices`' part.
extension Player: DevicePlayer {
    /// The song that plays elsewhere, waiting in a second player.
    struct Loaded {
        let player: AVQueuePlayer
        let item: AVPlayerItem
        let stream: ResolvedStream
        let entryID: UUID
    }

    // MARK: What is here

    var ownPlay: OwnPlay? {
        guard context != nil, let entry = currentEntry, let song = entry.song else { return nil }
        var place = QueuePlace(entry: entry.id, position: currentSeconds)
        if let play = loggedPlay, play.entry == entry.id {
            place.play = play.id
            place.heard = play.seconds + (heardSince.map { Self.seconds(ContinuousClock.now - $0) } ?? 0)
        }
        return OwnPlay(song: song, place: place, length: currentDuration ?? song.durationSeconds ?? 0,
                       isPlaying: [.playing, .buffering, .resolving].contains(state), isLoading: state == .buffering || state == .resolving,
                       problem: problem.map(PlaybackStrings.sentence), pausedSince: pausedSince)
    }

    var contents: QueueContents {
        QueueContents(ids: queue.lazy.filter { $0.song != nil }.map(\.id), original: originalOrder, isList: context?.kind == .list,
                      isShuffled: shuffle, repeats: repeatMode.rawValue, seed: radioSeed)
    }

    var sharedQueue: SharedQueue<Song> {
        let entries = queue.compactMap { entry in
            entry.song.map { song in
                SharedQueue<Song>.Entry(id: entry.id, song: song, source: .init(rawValue: entry.source.rawValue) ?? .list,
                                        isPicked: entry.source == .autoplay && isPicked(entry.id) ? true : nil)
            }
        }
        return SharedQueue(entries: entries, original: originalOrder, isList: context?.kind == .list, isShuffled: shuffle,
                           repeats: .init(rawValue: repeatMode.rawValue) ?? .off, seed: radioSeed)
    }

    private func isPicked(_ id: UUID) -> Bool { id == userStartedEntry && id != buttonStartedEntry }

    // MARK: What comes from there

    func adopt(_ shared: SharedQueue<Song>, at entry: UUID) {
        restoring = true
        let known = Dictionary(queue.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        queue = shared.entries.map { entry in
            QueueEntry(id: entry.id, videoID: entry.song.videoID, song: entry.song, query: known[entry.id]?.query, position: known[entry.id]?.position,
                       source: QueueSource(rawValue: entry.source.rawValue) ?? .list)
        }
        let ids = Set(queue.map(\.id))
        originalOrder = shared.original.filter(ids.contains)
        if originalOrder.count != queue.count { originalOrder = queue.map(\.id) }
        playedHistory = playedHistory.filter(ids.contains)
        shuffle = shared.isShuffled
        repeatMode = RepeatMode(rawValue: shared.repeats.rawValue) ?? .off
        context = QueueContext(kind: shared.isList ? .list : .single, name: context?.name ?? "Another device")
        if radioSeed != shared.seed {
            stopRadio()
            radioSeed = shared.seed
            radioIsAdopted = shared.seed != nil
        }
        if shared.entries.contains(where: { $0.id == entry && $0.isPicked == true }) {
            userStartedEntry = entry
            buttonStartedEntry = nil
        }
        linksRecorded = []
        skipsInARow = 0
        prepareAttempts = [:]
        networkAttempts = [:]
        playbackRetries = [:]
        currentIndex = index(of: entry) ?? 0
        lastCurrentID = currentEntry?.id
        restoring = false
        queueChanged()
    }

    func follow(_ new: AwayPlay, at entry: UUID) {
        let isFirst = away == nil
        away = new
        if isFirst { endSound() }
        if currentEntry?.id != entry, let index = index(of: entry) { currentIndex = index }
        restoredPosition = new.second
        currentDuration = new.length > 0 ? new.length : currentEntry?.song?.durationSeconds
        canRetry = true
        updateLoadingSign()
        updateNowPlaying()
    }

    /// Before the other device answers.
    func showAway(position: Double, isPlaying: Bool) {
        guard var new = away else { return }
        (new.position, new.at, new.isPlaying) = (position, .now, isPlaying)
        away = new
        updateLoadingSign()
        updateNowPlaying()
    }

    /// The queue that was just chosen here plays on the other device.
    func passQueue(startAt index: Int) {
        currentIndex = index
        restoredPosition = 0
        currentDuration = currentEntry?.song?.durationSeconds
        userStartedEntry = currentEntry?.id
        away = AwayPlay(isPlaying: true, isLoading: true, problem: nil, position: 0, length: currentDuration ?? 0)
        updateLoadingSign()
        queueChanged()
        devices?.passQueue()
    }

    /// Nothing sounds or loads here any more.
    private func endSound() {
        if sleepChoice != nil { clearSleepTimer(reason: "another device plays") }
        cancelSleepFade()
        stopHearing(write: true)
        loggedPlay = nil
        historyRecordedEntry = nil
        clearPlayer()
        radioTask?.cancel()
        radioTask = nil
        radioGeneration = UUID()
        if !radioStarted, radioSeed != nil { radioIsAdopted = true }
        prefetchTask?.cancel()
        prefetchTask = nil
        [offlineCheck, saveWait, loadRest].forEach { $0?.cancel() }
        stopAfterCurrent = nil
        waitsForNetwork = false
        resumeAfterInterruption = false
        resumeAt = [:]
        continueAt = nil
        stream = nil
        pausedOnPurpose = true
        state = .paused
    }

    // MARK: Here again

    /// Whatever played here or elsewhere ends; the current song goes on here from `seconds`.
    private func comeBack(at seconds: Double, _ place: QueuePlace?) {
        if away == nil, player.currentItem != nil || state != .paused { endSound() }
        away = nil
        guard let entry = currentEntry else { return }
        // What was loaded before the music left isn't in the player any more: the next song has to be loaded again.
        for i in queue.indices where queue[i].id != entry.id {
            switch queue[i].status {
            case .playing: queue[i].status = .played
            case .ready, .preparing, .retrying: queue[i].status = .waiting
            default: break
            }
        }
        restoredPosition = max(seconds, 0)
        resumeAt[entry.id] = seconds > 1 ? CMTime(seconds: seconds, preferredTimescale: 1000) : nil
        // It counts once, also when it moves.
        historyRecordedEntry = nil
        loggedPlay = nil
        if let place, let play = place.play, place.entry == entry.id, let song = entry.song {
            let heard = place.heard ?? 0
            loggedPlay = LoggedPlay(id: play, song: song, entry: entry.id, byAutoplay: entry.source == .autoplay && !isPicked(entry.id),
                                    seconds: heard, written: heard)
            historyRecordedEntry = entry.id
        }
        updateLoadingSign()
    }

    func standHere(at seconds: Double, _ place: QueuePlace?) {
        comeBack(at: seconds, place)
        guard let entry = currentEntry else { return }
        currentDuration = entry.song?.durationSeconds
        unloadedReason = "from another device, not loaded yet"
        pausedOnPurpose = true
        state = .paused
        pausedSince = Date()
        queueChanged()
    }

    func playHere(at seconds: Double, _ place: QueuePlace?) {
        comeBack(at: seconds, place)
        guard let index = currentIndex else { return }
        let wasPicked = isPicked(queue[index].id)
        startEntry(index, userInitiated: true)
        if !wasPicked { buttonStartedEntry = queue[index].id }
        checkAutoplayRefill()
    }

    func goOn() { _ = playAgain() }

    // MARK: Loading without a sound

    private static let loadLimit = 9.0

    func load(at seconds: @escaping @MainActor () -> Double, isReady: @escaping @MainActor (Bool) -> Void) {
        unload()
        guard let entry = currentEntry else { return isReady(false) }
        loadedTask = Task {
            do {
                let stream = try await resolve(entry, urgent: true)
                try Task.checkCancellation()
                let item = makeItem(stream, for: entry), second = Self.makePlayer()
                second.volume = 0
                second.actionAtItemEnd = .pause
                second.insert(item, after: nil)
                loaded = Loaded(player: second, item: item, stream: stream, entryID: entry.id)
                try await wait { item.status == .readyToPlay }
                // Where the music will be by the time it is loaded.
                await second.seek(to: CMTime(seconds: seconds() + 0.5, preferredTimescale: 1000))
                try await wait { item.isPlaybackLikelyToKeepUp }
                isReady(true)
            } catch {
                guard !Task.isCancelled else { return }
                if case .botCheck = Self.kind(of: error) {
                    backoff.trigger()
                    backoff.save()
                }
                metrics.recordQueueEvent("Devices: \(entry.videoID) can't be loaded: \(Self.shortReason(error))")
                isReady(false)
            }
        }
    }

    private func wait(for test: () -> Bool) async throws {
        var waited = 0.0
        while !test() {
            if let item = loaded?.item, item.status == .failed { throw item.error ?? ResolverError.failed("Playback failed", reports: []) }
            guard waited < Self.loadLimit else { throw ResolverError.failed("it takes too long", reports: []) }
            try await Task.sleep(for: .milliseconds(50))
            waited += 0.05
        }
    }

    func unload() {
        loadedTask?.cancel()
        loadedTask = nil
        loaded?.player.removeAllItems()
        loaded = nil
    }

    func playLoaded(at seconds: Double, _ place: QueuePlace?) {
        guard let new = loaded, index(of: new.entryID) != nil else {
            unload()
            return playHere(at: seconds, place)
        }
        loaded = nil
        loadedTask = nil
        comeBack(at: seconds, place)
        clearPlayer()
        let wasPicked = isPicked(new.entryID)
        userStartedEntry = new.entryID
        if !wasPicked { buttonStartedEntry = new.entryID }
        // As a crossfade takes its second player.
        player = new.player
        entryStream[new.entryID] = new.stream
        register(new.item, for: new.entryID)
        observePlayer(initial: false)
        let place = resumeAt.removeValue(forKey: new.entryID) ?? .zero
        state = .buffering
        currentItemChanged(new.item)
        continueAt = (new.entryID, place)
        setEvenLevel(for: queue[index(of: new.entryID) ?? 0], atOnce: true)
        activateSession()
        player.seek(to: place) { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.player.currentItem === new.item, self.state == .buffering else { return }
                    self.player.play()
                }
            }
        }
        checkAutoplayRefill()
    }

    // MARK: Pressed there

    func press(_ press: DeviceTalk.Press<Song>) {
        let isPlaying = ownPlay?.isPlaying == true
        // The other device shows the new song from the start of a mix: it means that one.
        if [.seek, .previous].contains(press.button), mixing != nil { stopCrossfade() }
        switch press.button {
        case .play: if !isPlaying { playPauseTapped() }
        case .pause: if isPlaying { pauseAnyway() }
        case .next: next()
        case .previous: previous()
        case .retry: retry()
        case .seek: if let seconds = press.seconds { seek(to: seconds) }
        case .jump: if let entry = press.entry { playFromQueue(entry) }
        case .move: if let entry = press.entry, let place = press.place { moveUpcoming(entry, to: place) }
        case .remove: if let entry = press.entry { remove([entry]) }
        case .clear: clearQueue()
        case .shuffle: toggleShuffle()
        case .repeats: cycleRepeat()
        case .add: addToQueue(press.songs ?? [], from: "another device")
        }
    }

    /// Also while the song still loads.
    private func pauseAnyway() {
        guard state == .resolving else { return togglePause() }
        let seconds = currentSeconds, place = ownPlay?.place
        clearPlayer()
        restoredPosition = seconds
        if let id = place?.entry { resumeAt[id] = seconds > 1 ? CMTime(seconds: seconds, preferredTimescale: 1000) : nil }
        unloadedReason = "paused on another device before it loaded"
        pausedOnPurpose = true
        state = .paused
    }

    func stayAwake(_ stays: Bool) {
        // What is loading ends it by itself, once there is sound.
        if stays { beginResumeTask() } else if state != .buffering, state != .resolving { endResumeTask() }
    }
}
