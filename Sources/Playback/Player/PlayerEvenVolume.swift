import AVFoundation
import Foundation

/// Even volume.
extension Player {
    // MARK: Even volume (0.44.0)

    /// The switch in Settings: heard at once.
    func evenVolumeChanged() {
        applyVolume()
    }

    func songLevel(of entry: QueueEntry) -> Float {
        EvenVolume.level(loudness: entryStream[entry.id]?.loudness ?? loudness[entry.videoID])
    }

    /// A song starts, or goes on with another link (then its level stays).
    func setEvenLevel(for entry: QueueEntry, atOnce: Bool = false) {
        if let known = entryStream[entry.id]?.loudness { loudness.set(known, for: entry.videoID) }
        if evenLevel?.entryID != entry.id {
            let value = loudness[entry.videoID]
            let level = songLevel(of: entry)
            evenLevel = (entry.id, level)
            metrics.recordQueueEvent("Loudness \(entry.videoID): "
                + (value.map { String(format: "%+.1f dB, volume %.0f %%", $0, level * 100) } ?? "not known"))
        }
        let level = evenLevel?.level ?? 1
        if atOnce || tail != nil || level <= evenNow {
            setEvenNow(level)
        } else {
            evenGlide?.cancel()
            evenGlide = Task { await self.glideEven(to: level, over: EvenVolume.rise) }
        }
    }

    func setEvenNow(_ level: Float) {
        evenGlide?.cancel()
        evenGlide = nil
        evenNow = level
        applyVolume()
    }

    private func glideEven(to level: Float, over seconds: Double) async {
        let from = evenNow
        let started = ContinuousClock.now
        while !Task.isCancelled {
            let progress = (ContinuousClock.now - started).milliseconds / 1000 / seconds
            evenNow = EvenVolume.glide(from: from, to: level, progress: progress)
            applyVolume()
            if progress >= 1 { return }
            try? await Task.sleep(for: .milliseconds(15))
        }
    }

    func watchEvenEnd(of item: AVPlayerItem) {
        if let old = evenEnd { old.player.removeTimeObserver(old.token) }
        evenEnd = nil
        let end = item.forwardPlaybackEndTime.seconds
        guard end.isFinite, end > EvenVolume.lead else { return }
        let time = CMTime(seconds: end - EvenVolume.lead, preferredTimescale: 1000)
        let id = ObjectIdentifier(item)
        let token = player.addBoundaryTimeObserver(forTimes: [NSValue(time: time)], queue: .main) { [weak self] in
            MainActor.assumeIsolated { self?.lowerForNext(after: id) }
        }
        evenEnd = (player, token)
    }

    /// Just before a song's end: down to the next song's level, if that one is turned down more.
    private func lowerForNext(after id: ObjectIdentifier) {
        guard let item = player.currentItem, ObjectIdentifier(item) == id, player.actionAtItemEnd == .advance,
              let following = player.items().dropFirst().first, let nextID = itemEntry[ObjectIdentifier(following)],
              let next = index(of: nextID) else { return }
        let level = songLevel(of: queue[next])
        guard level < evenNow else { return }
        evenGlide?.cancel()
        evenGlide = Task {
            await self.glideEven(to: level, over: EvenVolume.fall)
            // Still the same song: someone went back in it, or the next one was taken away.
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let own = self.evenLevel?.level else { return }
            await self.glideEven(to: own, over: EvenVolume.rise)
        }
    }

    /// A saved song without a value gets it for its next play, once it has been listened to for a while.
    func askLoudness(_ videoID: String, while item: AVPlayerItem) {
        guard PlaybackSettings.evenVolume, loudness[videoID] == nil else { return }
        saveWait = Task {
            try? await Task.sleep(for: .seconds(SavedSongRules.listenedFor))
            guard !Task.isCancelled, self.player.currentItem === item, !OfflineMode.shared.isOn, !self.backoff.isActive(),
                  self.loudness.shouldAsk(videoID) else { return }
            let directLinks = self.directLinks
            Task {
                guard let value = await directLinks.loudness(of: videoID) else { return }
                self.loudness.set(value, for: videoID)
                self.metrics.recordQueueEvent(String(format: "Loudness %@: %+.1f dB, from its next play", videoID, value))
            }
        }
    }
}
