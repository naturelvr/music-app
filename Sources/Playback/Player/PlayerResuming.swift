import AVFoundation
import Foundation
import MediaPlayer
import UIKit

/// Going on after a pause, a call or a pulled headphone, and what the lock screen shows.
extension Player {
    // MARK: Resuming

    /// Continues after a pause. A link that expires soon, was resolved on another
    /// network, failed while paused, or belongs to a reset player is replaced first,
    /// keeping the position; otherwise playback continues at once.
    func resume(source: String) {
        guard state == .paused, let index = currentIndex else { return }
        cancelSleepFade()
        // A timed sleep timer that ran out while the app was suspended: the user plays again, so it just ends.
        if let end = sleepEndsAt, end <= Date() { clearSleepTimer(reason: "ran out while suspended; cleared at resume") }
        let unloaded = unloadedReason
        unloadedReason = nil
        let entry = queue[index]
        let item = player.currentItem
        let pausedMinutes = pausedSince.map { Date().timeIntervalSince($0) / 60 } ?? 0
        state = .buffering
        if isInBackground { beginResumeTask() }

        Task {
            let network = await Connectivity.signature()
            // The user may have paused again, or started something else, meanwhile.
            guard self.state == .buffering, self.player.currentItem === item, self.currentIndex == index else { return }

            var nextNote = ""
            if let nextItem = self.player.items().first(where: { $0 !== item }),
               let nextID = self.itemEntry[ObjectIdentifier(nextItem)], let next = self.index(of: nextID),
               let reason = self.staleReason(for: self.queue[next], network: network) {
                self.unregister(nextItem)
                self.player.remove(nextItem)
                self.updateActionAtEnd()
                self.streamCache[self.queue[next].videoID] = nil
                self.queue[next].status = .waiting
                self.staleLinks[nextID] = nil
                self.needsPrepareNext = true
                nextNote = "; next song's link dropped (\(reason)), preparing it again"
            }

            let reason = item == nil
                ? (unloaded ?? (self.restoredPosition != nil ? "restored after launch, not loaded yet" : "audio system was reset"))
                : self.staleReason(for: entry, network: network)
            let head = String(format: "Resume (%@) after %.0f min: %@", source, pausedMinutes, self.linkSummary(entry, network: network))

            guard let reason else {
                self.metrics.recordQueueEvent(head + " -> same link" + nextNote)
                self.activateSession()
                self.player.play()
                self.startWatchdog()
                return
            }
            if item != nil && self.backoff.isActive() {
                self.metrics.recordQueueEvent(head + " -> \(reason), but bot-check back-off is active: trying the old link" + nextNote)
                self.activateSession()
                self.player.play()
                self.startWatchdog()
                return
            }
            self.metrics.recordQueueEvent(head + " -> new link (\(reason))" + nextNote)
            if let item, self.resumeAt[entry.id] == nil {
                let position = item.currentTime()
                if position.seconds > 1 { self.resumeAt[entry.id] = position }
            }
            self.staleLinks[entry.id] = nil
            // After a reset the cached link is still good; otherwise get a new one.
            self.startEntry(index, userInitiated: entry.id == self.userStartedEntry, fresh: item != nil, keepNext: true)
        }
    }

    /// Why `entry`'s link shouldn't be used any more, or nil if it's fine.
    private func staleReason(for entry: QueueEntry, network: String) -> String? {
        if let reason = staleLinks[entry.id] { return reason }
        if entryStream[entry.id]?.isSaved == true { return nil }
        if let expires = entryStream[entry.id]?.expiresAt, expires.timeIntervalSinceNow < Self.cacheMargin {
            let minutes = Int((expires.timeIntervalSinceNow / 60).rounded())
            return minutes > 0 ? "link expires in \(minutes) min" : "link expired \(-minutes) min ago"
        }
        // Offline there is no other link to get, and what is loaded still plays.
        if network != Connectivity.offline, let origin = linkOrigin[entry.videoID], origin.network != network {
            return "network changed: \(origin.network) -> \(network)"
        }
        return nil
    }

    /// Age, expiry and network of `entry`'s link, for the log.
    func linkSummary(_ entry: QueueEntry, network: String?) -> String {
        var parts: [String] = []
        if let origin = linkOrigin[entry.videoID] {
            parts.append("link \(Int(Date().timeIntervalSince(origin.at) / 60)) min old")
            if let network, network != origin.network {
                parts.append("resolved on [\(origin.network)], now [\(network)]")
            } else {
                parts.append("network [\(origin.network)]")
            }
        }
        if let expires = entryStream[entry.id]?.expiresAt {
            parts.append("expires in \(Int(expires.timeIntervalSinceNow / 60)) min")
        }
        return parts.isEmpty ? "no link info" : parts.joined(separator: ", ")
    }

    /// Debug: make the next resume (or replay) get new links, as if they had expired.
    func debugMarkLinksExpired() {
        var count = 0
        for item in player.items() {
            if let id = itemEntry[ObjectIdentifier(item)] {
                staleLinks[id] = "marked expired (debug)"
                count += 1
            }
        }
        streamCache = [:]
        metrics.recordQueueEvent("Debug: \(count) queued link(s) marked expired; cached links cleared")
    }

    func beginResumeTask() {
        endResumeTask()
        resumeTaskID = UIApplication.shared.beginBackgroundTask(withName: "Resume playback") { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.metrics.recordQueueEvent("Background time for resuming ran out")
                    self?.endResumeTask()
                }
            }
        }
    }

    func endResumeTask() {
        guard resumeTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(resumeTaskID)
        resumeTaskID = .invalid
    }

    // MARK: Interruptions and audio route

    struct Interruption {
        /// Nil if iOS sent an unknown type.
        let began: Bool?
        let shouldResume: Bool
        let reason: UInt?

        init(note: Notification) {
            let info = note.userInfo ?? [:]
            let type = (info[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            began = type.map { $0 == .began }
            let options = AVAudioSession.InterruptionOptions(rawValue: info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            shouldResume = options.contains(.shouldResume)
            reason = info[AVAudioSessionInterruptionReasonKey] as? UInt
        }
    }

    func interrupted(_ interruption: Interruption) {
        switch interruption.began {
        case true?:
            // iOS has paused (or is pausing) the player. Resume later only if we were
            // playing, not if the user had paused.
            let wasPlaying = state == .playing || state == .buffering || (state == .paused && !pausedOnPurpose)
            resumeAfterInterruption = wasPlaying && player.currentItem != nil
            metrics.recordQueueEvent("Interruption began (state \(state), reason \(interruption.reason.map { "\($0)" } ?? "-"), will resume if told: \(resumeAfterInterruption))")
            if state == .playing || state == .buffering {
                watchdog?.cancel()
                pendingTiming = nil
                state = .paused
            }
        case false?:
            let resume = resumeAfterInterruption && interruption.shouldResume && state == .paused
            metrics.recordQueueEvent("Interruption ended (shouldResume: \(interruption.shouldResume)) -> \(resume ? "resuming" : "staying paused")")
            resumeAfterInterruption = false
            if resume { self.resume(source: "after interruption") }
        case nil:
            metrics.recordQueueEvent("Interruption of unknown type")
        }
    }

    func routeChanged(_ reason: AVAudioSession.RouteChangeReason?) {
        let name: String = switch reason {
        case .newDeviceAvailable?: "new device"
        case .oldDeviceUnavailable?: "device removed"
        case .categoryChange?: "category change"
        case .override?: "override"
        case .wakeFromSleep?: "wake from sleep"
        case .noSuitableRouteForCategory?: "no suitable route"
        case .routeConfigurationChange?: "configuration change"
        default: "other (\(reason?.rawValue ?? 0))"
        }
        let output = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portName).joined(separator: ", ")
        metrics.recordQueueEvent("Audio route: \(name), now \(output.isEmpty ? "no output" : output)")
        guard reason == .oldDeviceUnavailable else { return }
        // iOS pauses when headphones are removed; show it and don't resume on reconnect.
        resumeAfterInterruption = false
        if (state == .playing || state == .buffering) && player.rate == 0 {
            watchdog?.cancel()
            pendingTiming = nil
            state = .paused
        }
        if state == .paused { pausedOnPurpose = true }
    }

    /// iOS restarted its audio system: every player is dead. Build a new one and
    /// continue the current song where it was (or on the next resume, if paused).
    func mediaServicesReset() {
        let wasPlaying = state == .playing || state == .buffering || state == .resolving
        let position = player.currentTime()
        metrics.recordQueueEvent("Audio system was reset (state \(state)); rebuilding the player")
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        } catch {
            metrics.audioSessionError = "setCategory after reset: \(error.localizedDescription)"
        }
        clearPlayer()
        player = Self.makePlayer()
        observePlayer()
        for i in queue.indices where i != currentIndex {
            switch queue[i].status {
            case .ready, .preparing, .retrying: queue[i].status = .waiting
            default: break
            }
        }
        guard let index = currentIndex, state != .idle, state != .failed else { return }
        let entry = queue[index]
        if position.isValid, position.seconds > 1 { resumeAt[entry.id] = position }
        if wasPlaying {
            startEntry(index, userInitiated: entry.id == userStartedEntry, keepNext: false)
        } else {
            state = .paused
            updateNowPlaying()
        }
    }

    // MARK: Lock screen info

    func updateNowPlaying() {
        defer { devices?.changed() }
        guard let nowPlayingCenter else { return }
        let entry = shownEntry
        let artist: String? = switch state {
        case .failed: PlaybackStrings.short(failure)
        default: entry?.song?.artist
        }
        let playbackState: MPNowPlayingPlaybackState = switch state {
        case .playing, .buffering, .resolving: .playing
        case .paused, .failed: .paused
        case .idle: .stopped
        }
        let elapsed = player.currentItem == nil && away == nil ? 0 : shownElapsed
        nowPlayingCenter.update(NowPlaying.Snapshot(
            entryID: entry?.id,
            title: entry?.title ?? "",
            artist: artist,
            album: entry?.song?.album,
            artworkURL: entry?.song?.artworkURL,
            coverSource: entry?.song?.coverSource,
            duration: shownDuration,
            elapsed: elapsed,
            // What another device plays stands here, paused: iOS has no buttons for it (0.59.0).
            playing: away == nil && isSounding,
            playbackState: playbackState,
            queueIndex: currentIndex,
            queueCount: queue.count,
            hasNext: away == nil && (hasNext || mixing != nil),
            canGoBack: away == nil && entry != nil,
            hasCurrent: entry != nil
        ))
    }

    // MARK: App state

    func appMovedToBackground() {
        isInBackground = true
        updateBackgroundMarker()
        // The switch "Moving covers" may have changed for the lock screen (0.48.0).
        updateNowPlaying()
        saveNow()
        store.finishWriting()
        writeHeard()
    }
}
