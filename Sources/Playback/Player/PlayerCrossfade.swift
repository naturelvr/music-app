import AVFoundation
import Foundation

/// From song to song: Crossfade, and the DJ on the beat.
extension Player {
    // MARK: Crossfade (0.37.0, design/player-0.35/CROSSFADE.md)

    /// What stands in the way of a fade after the current song; the next song if nothing does.
    private func crossfadeTarget() -> (next: QueueEntry?, obstacle: String?) {
        guard let current = currentIndex else { return (nil, "nothing playing") }
        let next = nextPlayableIndex(after: current).flatMap { $0 == current ? nil : queue[$0] }
        let queuedID = player.items().first { $0 !== player.currentItem }.flatMap { itemEntry[ObjectIdentifier($0)] }
        var s = CrossfadeRules.Situation()
        s.isOn = PlaybackSettings.crossfade
        s.repeatsOne = repeatMode == .one
        s.stopsAfterSong = stopAfterCurrent != nil || sleepChoice == .endOfTrack
        s.hasNext = next != nil
        s.length = currentDuration
        s.isOnAirPlay = AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .airPlay }
        if let next {
            s.nextIsReady = next.status == .ready && queuedID == next.id && entryStream[next.id] != nil
                && staleLinks[next.id] == nil && resumeAt[next.id] == nil
            s.nextLength = entryDuration[next.id]?.seconds ?? next.song?.durationSeconds
        }
        return (next, CrossfadeRules.obstacle(s))
    }

    /// Every 5 s while playing: near the song's end, loads the next song into a second player.
    /// With crossfade off nothing happens here, and there never is a second player.
    func prepareCrossfade() {
        guard PlaybackSettings.crossfade, standby == nil, tail == nil, let current = currentEntry,
              let length = currentDuration else { return }
        let left = length - elapsedSeconds
        let fade = PlaybackSettings.crossfadeLength
        // The DJ has its own time: earlier where it leaves out a quiet ending, later for a single bar.
        let mix = currentMix().flatMap { $0.start - elapsedSeconds >= Self.mixLead ? $0 : nil }
        if let mix {
            guard mix.start - elapsedSeconds <= CrossfadeRules.prepareWithin(for: 0) else { return }
        } else {
            guard left <= CrossfadeRules.prepareWithin(for: fade), left > CrossfadeRules.shortest(for: fade) else { return }
        }
        let target = crossfadeTarget()
        guard target.obstacle == nil, let next = target.next, let queued = entryStream[next.id] else {
            let note = "No crossfade after \(current.videoID): \(target.obstacle ?? "no link")"
            if note != crossfadeNote { metrics.recordQueueEvent(note) }
            crossfadeNote = note
            return
        }
        // From its file if it is on the phone by now, else a copy from the same link; the one queued in
        // `player` stays as the way without a fade.
        let stream = pair?.old == current.id && pair?.new == next.id ? pair?.file ?? queued : queued
        let item = makeItem(stream, for: next)
        entryStream[next.id] = queued
        let second = Self.makePlayer()
        second.volume = 0
        second.actionAtItemEnd = .pause
        second.insert(item, after: nil)
        standby = Standby(player: second, item: item, stream: stream, entryID: next.id, after: current.id, mix: mix)
        metrics.recordQueueEvent(String(format: "%@: loading %@%@, %.1f s before the end of %@", mix == nil ? "Crossfade" : "DJ",
                                        next.videoID, stream.isSaved ? " from the phone" : "", left, current.videoID))
        standbyTask = Task { [weak self] in
            if let mix = self?.standby?.mix { await self?.prepareMix(mix, with: second) }
            while true {
                guard !Task.isCancelled, let self, self.checkStandby() else { return }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    /// Puts the waiting song where the mix takes it up. Without that it just fades.
    private func prepareMix(_ mix: DJRules.Mix, with second: AVQueuePlayer) async {
        var waited = 0.0
        while !Task.isCancelled, second.status != .readyToPlay || second.currentItem?.status != .readyToPlay, waited < Self.mixLead {
            try? await Task.sleep(for: .milliseconds(50))
            waited += 0.05
        }
        guard !Task.isCancelled else { return }
        let isReady = await BeatStart.prepare(second, at: mix.newStart, rate: mix.rate)
        guard !Task.isCancelled, standby?.player === second else { return }
        if isReady {
            standby?.isPrepared = true
        } else {
            giveUpMix(because: "the next song didn't get ready")
        }
    }

    /// It fades as without the DJ.
    private func giveUpMix(because reason: String) {
        metrics.recordQueueEvent("DJ: no mix (\(reason))")
        standby?.mix = nil
        standby?.player.automaticallyWaitsToMinimizeStalling = true
    }

    /// False once there is nothing more to wait for: the fade started, or won't happen.
    private func checkStandby() -> Bool {
        guard let standby else { return false }
        let target = crossfadeTarget()
        guard state == .playing, currentEntry?.id == standby.after, target.obstacle == nil,
              target.next?.id == standby.entryID, let length = currentDuration else {
            dropStandby(because: target.obstacle ?? "playback changed")
            return false
        }
        if let mix = standby.mix {
            // Nil for a moment while the playing song buffers.
            guard let left = player.currentItem.flatMap({ BeatStart.seconds(until: mix.start, of: $0) }) else { return true }
            if left > CrossfadeRules.prepareWithin(for: 0) + 1 {
                dropStandby(because: "moved away from the end")
                return false
            }
            if left > BeatStart.ahead { return true }
            if standby.isPrepared, left > Self.latestOrder {
                startCrossfade(over: mix.length, mix: mix, in: left)
                return false
            }
            giveUpMix(because: standby.isPrepared ? "moved past its start" : "not ready in time")
        }
        let loaded = standby.item.status == .readyToPlay && standby.item.isPlaybackLikelyToKeepUp
        switch CrossfadeRules.step(left: length - elapsedSeconds, length: PlaybackSettings.crossfadeLength, loaded: loaded) {
        case .wait:
            return true
        case .giveUp:
            dropStandby(because: loaded ? "moved away from the end" : "the next song didn't load in time")
            return false
        case let .fade(seconds):
            startCrossfade(over: seconds)
            return false
        }
    }

    private func dropStandby(because reason: String?) {
        guard let dropped = standby else { return }
        standbyTask?.cancel()
        standbyTask = nil
        standby = nil
        dropped.player.removeAllItems()
        if let reason { metrics.recordQueueEvent("Crossfade: not now (\(reason))") }
    }

    /// The second player becomes `player` and starts; the old one only fades out from here. Everything
    /// else (lock screen, history, retries, the next song) goes on with `player` as always.
    /// With a `mix` it starts `wait` seconds from now, on the beat (0.47.0).
    private func startCrossfade(over seconds: Double, mix: DJRules.Mix? = nil, in wait: Double = 0) {
        guard let new = standby, let oldItem = player.currentItem,
              let oldID = itemEntry[ObjectIdentifier(oldItem)], let index = index(of: oldID) else {
            dropStandby(because: "no current song")
            return
        }
        standby = nil
        standbyTask = nil
        let old = player
        let oldVideoID = queue[index].videoID
        recordLink(oldItem, entryID: oldID, outcome: "ended (crossfade)", failed: false)
        // The old song's end or failure must not move the queue any more, and nothing follows it there.
        for item in old.items() {
            unregister(item)
            if item !== oldItem { old.remove(item) }
        }
        old.actionAtItemEnd = .pause
        queue[index].status = .played
        watchdog?.cancel()
        previousEnded = nil
        tail = (old, oldVideoID, 1, evenLevel?.entryID == oldID ? evenLevel?.level ?? 1 : 1)
        fadeInLevel = 0
        // Without the DJ a fade changes the song on screen at its start, as ever.
        if isDJOn {
            mixing = Mixing(entry: queue[index], duration: currentDuration, length: mix?.length ?? seconds)
            nowPlayingCenter?.prepare(self.index(of: new.entryID).flatMap { queue[$0].song?.artworkURL })
        }

        // Before play(): the player's first events must find the new song in place.
        player = new.player
        entryStream[new.entryID] = new.stream
        register(new.item, for: new.entryID)
        observePlayer(initial: false)
        currentItemChanged(new.item)
        applyVolume()
        let place = isInBackground ? "in the background" : "app open"
        if let mix {
            if BeatStart.start(player, at: mix.newStart, rate: mix.rate, when: oldItem, reaches: mix.start) {
                metrics.recordQueueEvent(String(format: "DJ %@ -> %@: %@, %@", oldVideoID, lastVideoID ?? "?", mix.summary, place))
                follow(mix, from: ContinuousClock.now + .seconds(wait), old: oldItem, new: new.item)
                return
            }
            metrics.recordQueueEvent("DJ: no mix (the playing song has no clock)")
            player.automaticallyWaitsToMinimizeStalling = true
        }
        player.play()
        metrics.recordQueueEvent(String(format: "Crossfade %@ -> %@: started, %.1f s, %@", oldVideoID, lastVideoID ?? "?", seconds, place))

        let started = ContinuousClock.now
        tailTask = Task { [weak self] in
            var fadeFrom: ContinuousClock.Instant?
            while true {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled, let self, self.tail != nil else { return }
                let now = ContinuousClock.now
                let waited = (now - started).milliseconds / 1000
                if fadeFrom == nil {
                    let sounds = self.player.timeControlStatus == .playing
                    guard sounds || waited >= CrossfadeRules.soundWait else { continue }
                    fadeFrom = now
                    self.metrics.recordQueueEvent(String(format: "Crossfade: new song %@ after %.0f ms",
                                                         sounds ? "sounds" : "still silent", waited * 1000))
                }
                guard let from = fadeFrom else { continue }
                // Until the old song's end, also when the new one came late.
                let span = max(seconds - (from - started).milliseconds / 1000, 1)
                let progress = (now - from).milliseconds / 1000 / span
                self.showMixing(progress < 0.5 ? .first : .second)
                let levels = CrossfadeRules.levels(progress)
                self.tail?.level = levels.old
                self.fadeInLevel = levels.new
                self.applyVolume()
                if progress >= 1 {
                    self.metrics.recordQueueEvent(String(format: "Crossfade: done after %.1f s", waited))
                    self.endTail()
                    return
                }
            }
        }
    }

    private func endTail() {
        tailTask?.cancel()
        tailTask = nil
        tail?.player.pause()
        tail?.player.removeAllItems()
        tail = nil
        fadeInLevel = 1
        endMixing()
        // A mix turned these off for the new song's start; the waiting also for its way back to its own speed.
        if player.rate == 0 || player.rate == 1 { player.automaticallyWaitsToMinimizeStalling = true }
        player.currentItem.flatMap { bassFilters.object(forKey: $0) }?.set(decibels: 0)
        applyVolume()
    }

    private func showMixing(_ part: Mixing.Part) {
        guard let mixing, mixing.part != part else { return }
        self.mixing?.part = part
    }

    /// The new song takes over on screen, too.
    private func endMixing() {
        guard mixing != nil else { return }
        mixing = nil
        updateNowPlaying()
    }

    /// The user or iOS did something else: the old song stops at once and the new one is at full volume.
    func stopCrossfade() {
        dropStandby(because: nil)
        endRateReturn()
        guard tail != nil else { return }
        metrics.recordQueueEvent("Crossfade: cut short")
        endTail()
    }

    /// The only place that sets the volume: the sleep timer's fade, the crossfade and even volume together.
    func applyVolume() {
        let isEven = PlaybackSettings.evenVolume
        player.volume = sleepLevel * fadeInLevel * (isEven ? evenNow : 1)
        if let tail { tail.player.volume = sleepLevel * tail.level * (isEven ? tail.even : 1) }
    }

    // MARK: DJ (0.47.0): the part of Crossfade that mixes on the beat

    /// The next song, waiting in the second player.
    struct Standby {
        let player: AVQueuePlayer
        let item: AVPlayerItem
        /// What the item was made from.
        let stream: ResolvedStream
        let entryID: UUID
        /// The song it follows.
        let after: UUID
        /// Nil: it fades as without the DJ.
        var mix: DJRules.Mix?
        /// It stands where the mix takes it up.
        var isPrepared = false
    }

    /// Two songs that follow each other, and what the DJ knows about them.
    struct DJPair {
        let old: UUID
        let new: UUID
        /// The next song's file on the phone.
        var file: ResolvedStream?
        var music: (old: SongMusic, new: SongMusic)?
    }

    /// The next song has to be loaded this long before the mix, in seconds.
    private static let mixLead: Double = 2
    /// Later than this, the start can't be ordered on the beat any more.
    private static let latestOrder: Double = 0.15

    var isDJOn: Bool { PlaybackSettings.crossfade && PlaybackSettings.dj }

    /// Every 5 s while playing: once enough of the current song is loaded, the next one comes onto the phone
    /// whole and both are read, long before they meet.
    func readPair() {
        guard isDJOn, standby == nil, tail == nil, let current = currentEntry, let item = player.currentItem else { return }
        let target = crossfadeTarget()
        guard target.obstacle == nil, let next = target.next, let stream = entryStream[next.id],
              pair?.old != current.id || pair?.new != next.id, stream.isSaved || isLoadedEnough(item) else { return }
        pairTask?.cancel()
        pair = DJPair(old: current.id, new: next.id)
        let canMix = bassFilters.object(forKey: item) != nil
        pairTask = Task {
            let songs = SavedSongs.shared
            if let line = await songs.save(next.videoID, from: stream.url, userAgent: stream.isDirect ? DirectLink.userAgent : nil) {
                self.metrics.recordQueueEvent(line)
            }
            guard !Task.isCancelled, var file = await self.savedStream(next.videoID), !Task.isCancelled else { return }
            file.loudness = stream.loudness
            self.pair?.file = file
            var old: SongMusicStore.Answer?
            if canMix {
                old = await SongMusicStore.shared.music(of: current.videoID)
                if let note = old?.note { self.metrics.recordQueueEvent(note) }
            }
            guard !Task.isCancelled else { return }
            // Also without a mix now: it is the old one next time.
            let new = await SongMusicStore.shared.music(of: next.videoID)
            if let note = new.note { self.metrics.recordQueueEvent(note) }
            guard !Task.isCancelled else { return }
            let name = "DJ \(current.videoID) -> \(next.videoID)"
            guard canMix else {
                self.metrics.recordQueueEvent("\(name): fades, the first doesn't play from the phone")
                return
            }
            guard let one = old?.music, let other = new.music else {
                self.metrics.recordQueueEvent("\(name): fades, not enough is known")
                return
            }
            self.pair?.music = (one, other)
            let plan = self.currentMix().map { "planned \($0.summary)" } ?? "fades, the bass filter doesn't work"
            self.metrics.recordQueueEvent("\(name): \(plan)")
        }
    }

    /// How the current song goes over into the next; nil: as without the DJ.
    private func currentMix() -> DJRules.Mix? {
        guard isDJOn, let pair, let music = pair.music, pair.old == currentEntry?.id, pair.new == crossfadeTarget().next?.id,
              let item = player.currentItem, bassFilters.object(forKey: item)?.isWorking == true else { return nil }
        return DJRules.mix(from: music.old, to: music.new, limit: PlaybackSettings.crossfadeLength)
    }

    /// Moves volume and bass of both songs until the old one is gone. `from`: when the new one starts.
    private func follow(_ mix: DJRules.Mix, from: ContinuousClock.Instant, old: AVPlayerItem, new: AVPlayerItem) {
        let oldBass = bassFilters.object(forKey: old), newBass = bassFilters.object(forKey: new)
        newBass?.set(decibels: DJRules.levels(0, of: mix).newBass)
        tailTask = Task { [weak self] in
            var isChecked = false
            while true {
                try? await Task.sleep(for: .milliseconds(25))
                guard !Task.isCancelled, let self, self.tail != nil else { return }
                let since = (ContinuousClock.now - from).milliseconds / 1000
                guard since >= 0 else { continue }
                self.showMixing(since < mix.length / 2 ? .first : .second)
                if !isChecked, since >= 0.5 {
                    isChecked = true
                    // The old song's place, on its own clock: how far the new one is from where it should be.
                    let should = mix.newStart + (old.currentTime().seconds - mix.start) * mix.rate
                    self.metrics.recordQueueEvent(String(format: "DJ: %.0f ms beside the beat, bass filters %@",
                                                         (new.currentTime().seconds - should) * 1000,
                                                         oldBass?.isWorking == true && newBass?.isWorking == true ? "work" : "don't work"))
                }
                let levels = DJRules.levels(since / mix.length, of: mix)
                self.tail?.level = Float(levels.old)
                self.fadeInLevel = Float(levels.new)
                oldBass?.set(decibels: levels.oldBass)
                newBass?.set(decibels: levels.newBass)
                self.applyVolume()
                if since >= mix.length {
                    self.metrics.recordQueueEvent("DJ: done")
                    self.endTail()
                    self.returnRate(after: mix, of: new)
                    return
                }
            }
        }
    }

    /// Back to the song's own speed, too slowly to hear.
    private func returnRate(after mix: DJRules.Mix, of item: AVPlayerItem) {
        guard mix.rate != 1 else { return }
        rateTask?.cancel()
        let from = ContinuousClock.now
        rateTask = Task { [weak self] in
            while true {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { return }
                let rate = DJRules.rate(of: mix, after: (ContinuousClock.now - from).milliseconds / 1000)
                guard rate != 1, self.player.currentItem === item else {
                    self.endRateReturn()
                    return
                }
                // Paused: the next play() is at its own speed.
                guard self.player.rate != 0 else { return }
                self.player.rate = Float(rate)
            }
        }
    }

    private func endRateReturn() {
        rateTask?.cancel()
        rateTask = nil
        if player.rate != 0, player.rate != 1 { player.rate = 1 }
        player.automaticallyWaitsToMinimizeStalling = true
    }
}
