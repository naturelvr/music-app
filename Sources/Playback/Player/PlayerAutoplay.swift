import Foundation

/// Autoplay: similar songs after the list.
extension Player {
    // MARK: Autoplay

    func stopRadio() {
        radioTask?.cancel()
        radioTask = nil
        radioGeneration = UUID()
        radioSeed = nil
        radioStarted = false
        radioIsAdopted = false
        radioSource = nil
        radioContinuation = nil
        radioBuffer = []
        radioPools = []
        radioAsked = []
        radioRetryPending = false
        radioRetryUsed = false
        radioFailure = nil
        radioDismissed = []
        radioEmptyRounds = 0
        finishedSongs = []
        artistSkips = ArtistSkips()
        prefetchTask?.cancel()
        prefetchTask = nil
    }

    /// Similar songs from this one's radio and others that fit; replaces any earlier autoplay list.
    func startRadio(seed: String) {
        radioSeed = seed
        fetchRadio()
    }

    /// The first radio, or more songs when it was there already.
    func fetchRadio() {
        guard let seed = radioSeed, radioTask == nil, away == nil else { return }
        // Settings > Playback > Autoplay off (0.23.0): no first page and no refills.
        guard PlaybackSettings.autoplay else {
            metrics.recordQueueEvent("Autoplay: off in Settings, no radio for \(seed)")
            return
        }
        let generation = radioGeneration
        radioTask = Task { [weak self] in
            guard let self else { return }
            let isThere = await self.loadAutoplay(seed, generation)
            guard generation == self.radioGeneration else { return }
            self.radioTask = nil
            self.refreshDebugLines()
            if isThere { self.checkAutoplayRefill() }
        }
        refreshDebugLines()
    }

    /// The songs that learn (0.50.0). False: the internet didn't answer, the next song change tries again.
    private func loadAutoplay(_ seed: String, _ generation: UUID) async -> Bool {
        func isOver() -> Bool { Task.isCancelled || generation != radioGeneration }
        var added = 0
        if !radioStarted {
            let song = queue.first { $0.videoID == seed }?.song
            do {
                let (page, source, note) = try await AutoplayMaker.firstRadio(seed, of: song, radio)
                guard !isOver() else { return false }
                radioStarted = true
                radioIsAdopted = false
                radioSource = source
                radioContinuation = page.continuation
                radioFailure = nil
                radioPools = [page.songs]
                radioAsked = [seed, source]
                metrics.recordRadio("\(source): " + page.detail)
                if let note { metrics.recordQueueEvent("Autoplay: \(note)") }
            } catch {
                guard !isOver(), !(error is CancellationError) else { return false }
                radioFailed(seed, error, isFirst: true)
                return false
            }
            // The next song doesn't wait for the other radios.
            added += await chooseAutoplay(AutoplayRules.firstSongs, generation)
            guard !isOver() else { return false }
        }
        let answered = await askMoreRadios(generation)
        guard !isOver() else { return false }
        let have = upcoming.filter { $0.source == .autoplay }.count
        added += await chooseAutoplay(QueueValues.Engine.autoplayTarget - have, generation)
        guard !isOver() else { return false }
        if added > 0 {
            radioEmptyRounds = 0
        } else if answered {
            radioEmptyRounds += 1
        }
        return added > 0 || answered
    }

    /// The radios of songs that went well in this queue and of favourites that fit, and the next page of the first
    /// radio when little is left. False: none of them answered.
    private func askMoreRadios(_ generation: UUID) async -> Bool {
        let known = await taste?.current() ?? AutoplayKnowledge()
        guard generation == radioGeneration else { return false }
        let seeds = await AutoplayMaker.seeds(askForAutoplay(0), known)
        guard generation == radioGeneration, let source = radioSource ?? radioSeed else { return false }
        let token = radioPools.reduce(0) { $0 + $1.count } < QueueValues.Engine.autoplayPoolLow ? radioContinuation : nil
        guard !seeds.isEmpty || token != nil else { return true }

        typealias Answer = (song: Song?, page: Result<RadioPage, any Error>)
        let radio = self.radio
        let answers = await withTaskGroup(of: Answer.self) { group in
            for song in seeds {
                group.addTask {
                    do { return (song, .success(try await radio.radio(for: song.videoID))) } catch { return (song, .failure(error)) }
                }
            }
            if let token {
                group.addTask {
                    do { return (nil, .success(try await radio.more(for: source, continuation: token))) } catch { return (nil, .failure(error)) }
                }
            }
            var answers: [Answer] = []
            for await answer in group { answers.append(answer) }
            return answers
        }
        guard generation == radioGeneration, !Task.isCancelled else { return false }

        var answered = false
        for (song, result) in answers {
            switch result {
            case let .success(page):
                answered = true
                radioFailure = nil
                metrics.recordRadio("\(song?.videoID ?? source): " + page.detail)
                if let song {
                    radioAsked.insert(song.videoID)
                    radioPools.append(page.songs)
                    metrics.recordAutoplay("Also asked for the radio of \(song.title) – \(song.artist)")
                } else {
                    radioContinuation = page.continuation
                    if radioPools.isEmpty { radioPools = [[]] }
                    radioPools[0] += page.songs
                }
            case let .failure(error):
                radioFailed(song?.videoID ?? source, error, isFirst: false)
            }
        }
        // The first one stays, of the others the newest.
        while radioPools.count > QueueValues.Engine.autoplayPools { radioPools.remove(at: 1) }
        return answered
    }

    private func radioFailed(_ id: String, _ error: any Error, isFirst: Bool) {
        let detail = (error as? SearchError)?.detail ?? String(describing: error)
        radioFailure = Self.shortReason(error)
        metrics.recordRadio("\(id): \(isFirst ? "first radio" : "more songs") failed: \(detail)")
        metrics.recordQueueEvent("Autoplay request failed for \(id): \(Self.shortReason(error))")
        if isFirst && !radioRetryUsed {
            radioRetryPending = true
            metrics.recordQueueEvent("Autoplay: one retry when \(id) is half played")
        }
    }

    private func askForAutoplay(_ count: Int) -> AutoplayMaker.Ask {
        let first = queue.first { $0.videoID == radioSeed }?.song ?? radioPools.first?.first { $0.videoID == radioSeed }
        return AutoplayMaker.Ask(first: first, pools: radioPools, queue: queue.compactMap(\.song) + radioBuffer, dismissed: radioDismissed,
                                 mutedArtists: artistSkips.muted, finished: finishedSongs, asked: radioAsked, count: count)
    }

    /// Chooses songs and adds them to the queue. Returns how many.
    private func chooseAutoplay(_ count: Int, _ generation: UUID) async -> Int {
        guard count > 0 else { return 0 }
        let known = await taste?.current() ?? AutoplayKnowledge()
        guard generation == radioGeneration else { return 0 }
        let (choices, pools) = await AutoplayMaker.choose(askForAutoplay(count), known)
        guard generation == radioGeneration, !Task.isCancelled else { return 0 }
        radioPools = pools
        for choice in choices { metrics.recordAutoplay("\(choice.song.title) – \(choice.song.artist): \(choice.reason)") }
        // An artist can have been skipped twice in the meantime.
        return addAutoplay(choices.map(\.song).filter { !artistSkips.muted.contains(SameSong.artistKey($0.artist)) })
    }

    /// Adds chosen songs (no duplicates of the queue or the playing song) up to the target; the rest
    /// waits in the buffer. With shuffle on, the new songs are added in a random order.
    @discardableResult
    private func addAutoplay(_ songs: [Song]) -> Int {
        var known = Set(queue.map(\.videoID))
        if let seed = radioSeed { known.insert(seed) }
        known.formUnion(radioDismissed)
        var fresh: [Song] = []
        for song in radioBuffer + songs where known.insert(song.videoID).inserted {
            fresh.append(song)
        }
        // Switched off, or the list repeats, while the page was loading: kept for later.
        guard PlaybackSettings.autoplay, repeatMode != .all || context?.kind == .single else {
            radioBuffer = fresh
            refreshDebugLines()
            return fresh.count
        }
        let have = upcoming.filter { $0.source == .autoplay }.count
        let take = max(QueueValues.Engine.autoplayTarget - have, 0)
        let added = fresh.prefix(take).map {
            QueueEntry(videoID: $0.videoID, song: $0, query: nil, position: nil, source: .autoplay)
        }
        radioBuffer = Array(fresh.dropFirst(take))
        metrics.recordQueueEvent("Autoplay: +\(added.count) songs (\(radioPools.reduce(0) { $0 + $1.count }) more in \(radioPools.count) radios, \(radioBuffer.count) buffered)")
        guard !added.isEmpty else {
            refreshDebugLines()
            return 0
        }
        originalOrder += added.map(\.id)
        queue += shuffle ? added.shuffled() : added
        // The next song may not have existed until now.
        if soundStartedAt != nil { prepareNext() } else { needsPrepareNext = true }
        updateNowPlaying()
        queueChanged()
        checkAutoplayRefill()
        return added.count
    }

    /// Fewer than ~12 upcoming autoplay songs: top up from the buffer, else choose more.
    /// Not with repeat all (it loops the songs loaded so far). Nothing asked for yet (a list, or the
    /// setting was off): the first radio once few songs are left, from the last song (0.36.0).
    func checkAutoplayRefill() {
        guard context != nil, away == nil, PlaybackSettings.autoplay, repeatMode != .all, radioTask == nil else { return }
        guard radioStarted else {
            if radioIsAdopted, radioSeed != nil {
                if upcoming.filter({ $0.source == .autoplay }).count < QueueValues.Engine.autoplayRefillBelow { fetchRadio() }
                return
            }
            let own = upcoming.filter { $0.source != .autoplay && !$0.isSkipped }.count
            guard radioSeed == nil, own < QueueValues.Engine.autoplayStartBelow, let last = queue.last else { return }
            startRadio(seed: last.videoID)
            return
        }
        let have = upcoming.filter { $0.source == .autoplay }.count
        guard have < QueueValues.Engine.autoplayRefillBelow else { return }
        if !radioBuffer.isEmpty {
            addAutoplay([])
        } else if radioEmptyRounds < 3 {
            // After three rounds without anything new there is nothing left.
            fetchRadio()
        }
    }

    /// Next was pressed early on a song autoplay chose: after the second in a row by one artist, the artist's
    /// other songs leave the queue (0.50.0). The play log has the rest.
    func noteEarlySkip(of song: Song) {
        let artist = SameSong.artistKey(song.artist)
        guard artistSkips.skipped(artist) else { return }
        radioBuffer.removeAll { SameSong.artistKey($0.artist) == artist }
        let rest = upcoming
        let out = rest.filter { entry in
            entry.source == .autoplay && entry.song.map { SameSong.artistKey($0.artist) == artist } ?? false
        }
        metrics.recordAutoplay("\(song.artist) skipped twice: \(out.count) more songs taken out")
        // Something has to stay for this Next.
        guard !out.isEmpty, out.count < rest.count else { return }
        takeOut(Set(out.map(\.id)))
    }

    /// Settings > Autoplay or the queue's button changed (0.36.0): off takes the similar songs still
    /// to play out, on brings them back or asks for them.
    func autoplaySettingChanged() {
        let on = PlaybackSettings.autoplay
        guard on != autoplayWasOn else { return }
        autoplayWasOn = on
        // The device that plays has the same setting.
        guard away == nil else { return }
        metrics.recordQueueEvent("Autoplay \(on ? "on" : "off")")
        if on {
            if !radioStarted, radioTask == nil {
                radioSeed = nil
                radioRetryPending = false
                radioRetryUsed = false
                radioFailure = nil
            }
            checkAutoplayRefill()
        } else {
            withdrawAutoplay()
        }
        queueChanged()
    }

    /// The similar songs still to play leave the queue and wait in the buffer.
    func withdrawAutoplay() {
        let out = shownUpcoming.filter { $0.source == .autoplay }
        guard !out.isEmpty else { return }
        radioBuffer = out.compactMap(\.song) + radioBuffer
        takeOut(Set(out.map(\.id)))
    }
}
