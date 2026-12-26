import AVFoundation
import Combine
import Foundation

/// From a link or a saved file to something that plays.
extension Player {
    // MARK: Items

    /// The song's real length. AVPlayer reports about twice the real length
    /// for YouTube's m4a audio, so playback is stopped at this time instead.
    static func realDuration(_ stream: ResolvedStream, song: Song?) -> (seconds: Double, source: String)? {
        if let seconds = stream.duration, seconds > 0 {
            return (seconds, "URL dur")
        }
        if let seconds = song?.durationSeconds, seconds > 0 {
            // Whole seconds, rounded down by the service: allow 1 s so the end isn't cut.
            return (seconds + 1, "search length +1 s")
        }
        return nil
    }

    static func makePlayer() -> AVQueuePlayer {
        let player = AVQueuePlayer()
        // Another device can't open the made-up address of a song's pieces. Sound over AirPlay isn't affected.
        player.allowsExternalPlayback = false
        return player
    }

    /// In pieces, AVPlayer loads only a little ahead. Once a song is really being listened to, load
    /// the rest, so it survives a tunnel; a song that is only tried out doesn't use the data.
    func loadRestLater() {
        loadRest?.cancel()
        guard stream?.pieces != nil, let item = player.currentItem, let seconds = currentDuration else { return }
        loadRest = Task {
            try? await Task.sleep(for: Self.loadRestDelay)
            guard !Task.isCancelled, self.player.currentItem === item else { return }
            item.preferredForwardBufferDuration = seconds
        }
    }

    /// Keeps the current song on the phone once it has been listened to for a while. AVPlayer doesn't
    /// give out what it loaded, so this downloads the song again, after AVPlayer has enough.
    func saveLater() {
        saveWait?.cancel()
        guard let stream, let item = player.currentItem, let entry = currentEntry else { return }
        let songs = SavedSongs.shared
        if stream.isSaved {
            Task { await songs.played(entry.videoID) }
            askLoudness(entry.videoID, while: item)
            return
        }
        saveWait = Task {
            let step = 5.0
            var heard = 0.0
            while true {
                try? await Task.sleep(for: .seconds(step))
                guard !Task.isCancelled, self.player.currentItem === item else { return }
                if self.player.timeControlStatus == .playing { heard += step }
                guard heard >= SavedSongRules.listenedFor, self.isLoadedEnough(item) else { continue }
                break
            }
            // Goes on when the next song starts.
            Task {
                guard let line = await songs.save(entry.videoID, from: stream.url,
                                                  userAgent: stream.isDirect ? DirectLink.userAgent : nil) else { return }
                self.metrics.recordQueueEvent(line)
                await self.tidySavedSongs()
            }
        }
    }

    /// Enough of the current song is loaded for a moving cover's download not to hold it up (0.46.0).
    var isReadyForCoverDownload: Bool {
        player.currentItem.map { isLoadedEnough($0, ahead: SavedSongRules.coverLoadedAhead) } ?? (away != nil)
    }

    /// Returns once the current song sounds, or doesn't try to: what loads beside it waits that long.
    func songComesFirst() async {
        while !Task.isCancelled, state == .resolving || state == .buffering { try? await Task.sleep(for: .milliseconds(200)) }
    }

    func isLoadedEnough(_ item: AVPlayerItem, ahead: Double = SavedSongRules.loadedAhead) -> Bool {
        let now = item.currentTime()
        guard let length = currentDuration,
              let range = item.loadedTimeRanges.map(\.timeRangeValue).first(where: { $0.containsTime(now) }) else { return false }
        return SavedSongRules.isLoadedEnough(position: now.seconds, loadedUntil: range.end.seconds, length: length, ahead: ahead)
    }

    func tidySavedSongs() async {
        let loaded = player.items().compactMap { itemEntry[ObjectIdentifier($0)] }.compactMap { index(of: $0) }
        var inUse = Set(loaded.map { queue[$0].videoID })
        if let tail { inUse.insert(tail.videoID) }
        let result = await SavedSongs.shared.tidy(inUse: inUse)
        if !result.removed.isEmpty {
            metrics.recordQueueEvent("Saved songs removed (not played for 60 days, or over the limit): \(result.removed.joined(separator: ", "))")
        }
        savedDebugLine = "Saved songs: \(result.summary)"
        let saved = await SavedSongs.shared.all()
        loudness.keep(only: saved.union(inUse))
    }

    /// A song to listen to outside the queue (Import, 0.49.0), found the same way as the queue's.
    func previewItem(for song: Song) async throws -> AVPlayerItem {
        let entry = QueueEntry(videoID: song.videoID, song: song, query: nil, position: nil)
        defer {
            entryStream[entry.id] = nil
            entryDuration[entry.id] = nil
        }
        do {
            let stream = try await resolve(entry, urgent: true)
            let wait = stream.availableAt.timeIntervalSinceNow
            if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
            metrics.recordQueueEvent("Import: listening to \(song.videoID), \(stream.source ?? "?")")
            return makeItem(stream, for: entry)
        } catch {
            metrics.recordQueueEvent("Import: \(song.videoID) can't be played: \(Self.shortReason(error))")
            throw error
        }
    }

    func makeItem(_ stream: ResolvedStream, for entry: QueueEntry) -> AVPlayerItem {
        let asset = stream.pieces.flatMap { PieceAssets.shared.asset(for: stream.url, pieces: $0) }
        let item = asset.map { AVPlayerItem(asset: $0) } ?? AVPlayerItem(url: stream.url)
        entryStream[entry.id] = stream
        staleLinks[entry.id] = nil
        if let real = Self.realDuration(stream, song: entry.song) {
            item.forwardPlaybackEndTime = CMTime(seconds: real.seconds, preferredTimescale: 1000)
            entryDuration[entry.id] = real
        } else {
            entryDuration[entry.id] = nil
            metrics.recordQueueEvent("No real duration for \(entry.videoID): using AVPlayer's end")
        }
        // Before it plays: a filter that comes later is heard as a gap.
        if stream.isSaved, isDJOn {
            let filter = BassFilter()
            if let mix = filter.mix() {
                item.audioMix = mix
                bassFilters.setObject(filter, forKey: item)
            }
        }
        return item
    }

    func register(_ item: AVPlayerItem, for entryID: UUID) {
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

        NotificationCenter.default.publisher(for: AVPlayerItem.newErrorLogEntryNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] _ in
                MainActor.assumeIsolated {
                    guard let item else { return }
                    self?.replaceIfRefused(item)
                }
            }
            .store(in: &observers)

        itemObservers[key] = observers
    }

    /// When YouTube refuses a song's pieces, AVPlayer only logs it and keeps waiting (seen on a Mac,
    /// 22 Dec 2026), so this makes it a failure. Music that is still loaded plays on until it runs out.
    func replaceIfRefused(_ item: AVPlayerItem) {
        guard let entryID = itemEntry[ObjectIdentifier(item)], entryStream[entryID]?.pieces != nil,
              player.currentItem !== item || state == .buffering,
              let last = item.errorLog()?.events.last,
              last.errorStatusCode == Self.refusedCode || last.errorComment?.contains("HTTP 403") == true else { return }
        let error = NSError(domain: "CoreMediaErrorDomain", code: Self.refusedCode,
                            userInfo: [NSLocalizedDescriptionKey: "HTTP 403 for a piece of the song"])
        itemFailed(item, title: "Playback failed", error: error)
    }

    func unregister(_ item: AVPlayerItem) {
        let key = ObjectIdentifier(item)
        itemObservers[key] = nil
        itemEntry[key] = nil
    }

    func clearPlayer() {
        stopCrossfade()
        recordCurrentLink(outcome: "stopped")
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
        updateActionAtEnd()
    }

    func index(of entryID: UUID) -> Int? {
        queue.firstIndex { $0.id == entryID }
    }

    /// The next playable song in play order; with repeat all it wraps to the start (possibly to
    /// `index` itself, when it is the only playable song). Without internet the next one that is on
    /// the phone, if there is one (`QueueOrdering.nextOffline`).
    func nextPlayableIndex(after index: Int) -> Int? {
        // With internet, every time: no list to build.
        guard OfflineMode.shared.isOn else {
            if let next = queue.indices.first(where: { $0 > index && !queue[$0].isSkipped }) { return next }
            return repeatMode == .all ? queue.indices.first { !queue[$0].isSkipped } : nil
        }
        return QueueOrdering.nextOffline(after: index, count: queue.count, wrap: repeatMode == .all,
                                         isSkipped: { queue[$0].isSkipped }, canPlay: { canPlayNow(queue[$0]) })
    }
}
