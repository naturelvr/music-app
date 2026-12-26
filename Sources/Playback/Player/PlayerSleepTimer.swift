import AVFoundation
import Foundation

/// The sleep timer.
extension Player {
    // MARK: Sleep timer (0.14.0)

    /// Starts or replaces the sleep timer. Timed options keep an absolute end date (not a counter),
    /// so they also run out correctly with the screen locked; playing audio keeps the app running.
    func setSleepTimer(_ choice: SleepChoice) {
        guard away == nil else { return }
        sleepTask?.cancel()
        sleepTask = nil
        sleepChoice = choice
        switch choice {
        case let .minutes(minutes):
            let end = Date().addingTimeInterval(Double(minutes) * 60)
            sleepEndsAt = end
            sleepTask = Task { [weak self] in
                while true {
                    let left = end.timeIntervalSinceNow
                    if left <= 0 { break }
                    try? await Task.sleep(for: .seconds(min(left, 30)))
                    if Task.isCancelled { return }
                }
                self?.sleepTimerRanOut()
            }
            metrics.recordQueueEvent("Sleep timer: \(minutes) min (until \(Self.clock(end)))")
        case .endOfTrack:
            sleepEndsAt = nil
            metrics.recordQueueEvent("Sleep timer: end of track")
        }
        updateActionAtEnd()
    }

    func turnOffSleepTimer() {
        guard sleepChoice != nil else { return }
        clearSleepTimer(reason: "turned off")
    }

    /// Debug screen: "Sleep timer: off / N s left / end of track".
    func sleepDebugLine(at now: Date) -> String {
        switch sleepChoice {
        case nil: return "Sleep timer: off"
        case .endOfTrack: return "Sleep timer: end of track"
        case .minutes:
            let left = max(Int((sleepEndsAt?.timeIntervalSince(now) ?? 0).rounded(.up)), 0)
            return "Sleep timer: \(left) s left"
        }
    }

    func clearSleepTimer(reason: String) {
        sleepTask?.cancel()
        sleepTask = nil
        sleepChoice = nil
        sleepEndsAt = nil
        updateActionAtEnd()
        metrics.recordQueueEvent("Sleep timer off (\(reason))")
    }

    /// A timed sleep timer ran out: fade out over ~3 s, then pause; the timer clears.
    private func sleepTimerRanOut() {
        clearSleepTimer(reason: "ran out")
        switch state {
        case .playing, .buffering:
            cancelSleepFade()
            let steps = QueueValues.SleepTimer.fadeSteps
            fadeTask = Task { [weak self] in
                for step in 1...steps {
                    try? await Task.sleep(for: .seconds(QueueValues.SleepTimer.fadeSeconds / Double(steps)))
                    guard let self, !Task.isCancelled else { return }
                    self.sleepLevel = Float(steps - step) / Float(steps)
                    self.applyVolume()
                }
                guard let self, !Task.isCancelled else { return }
                if self.state == .playing || self.state == .buffering {
                    self.togglePause()
                    self.metrics.recordQueueEvent("Sleep timer: paused after the fade-out")
                }
                self.sleepLevel = 1
                self.applyVolume()
                self.fadeTask = nil
            }
        case .resolving:
            // Nothing makes sound yet: stop loading and stay paused on this song.
            clearPlayer()
            unloadedReason = "stopped by the sleep timer before it loaded"
            pausedOnPurpose = true
            state = .paused
            metrics.recordQueueEvent("Sleep timer: stopped loading, paused")
        default:
            metrics.recordQueueEvent("Sleep timer ran out while not playing: nothing to pause")
        }
    }

    /// The user plays or starts something during the fade-out: full volume again.
    func cancelSleepFade() {
        guard fadeTask != nil else { return }
        fadeTask?.cancel()
        fadeTask = nil
        sleepLevel = 1
        applyVolume()
    }

    /// "End of track": the current song ended; pause instead of moving on, also with repeat one or
    /// all (no replay). The next song (in order) becomes current, paused at 0, so Play continues the
    /// queue; with repeat one, or at the end of the queue, the ended song stays, paused at 0.
    func sleepEndOfTrack(_ item: AVPlayerItem, index: Int) {
        clearSleepTimer(reason: "end of track reached")
        previousEnded = nil
        watchdog?.cancel()
        pausedOnPurpose = true
        if repeatMode != .one, let next = nextPlayableIndex(after: index), next != index {
            clearPlayer()
            queue[index].status = .played
            currentIndex = next
            queue[next].status = .waiting
            restoredPosition = 0
            stream = nil
            currentDuration = queue[next].song?.durationSeconds
            unloadedReason = "paused by the sleep timer (end of track) before this song"
            state = .paused
            metrics.recordQueueEvent("Sleep timer: \(queue[index].videoID) ended, paused before \(queue[next].videoID)")
        } else {
            queue[index].status = .playing
            player.pause()
            player.seek(to: .zero)
            state = .paused
            metrics.recordQueueEvent("Sleep timer: \(queue[index].videoID) ended, paused on it at 0 s")
        }
        queueChanged()
    }
}
