import Foundation

/// The sleep timer, by the rules of the iPhone's (`Sources/Playback/Player/PlayerSleepTimer.swift`).
extension Engine {
    struct Rest {
        /// Minutes, -1: the end of the track, 0: off.
        var choice = 0
        var task: Task<Void, Never>?
        var fade: Task<Void, Never>?
        /// How much of the volume is left while it fades.
        var level = 1.0
    }

    private static let fadeSeconds = 3.0
    private static let fadeSteps = 30

    func setSleep(_ choice: Int) {
        rest.task?.cancel()
        rest.task = nil
        rest.choice = choice
        var ends = Date.now
        if choice > 0 {
            ends += Double(choice) * 60
            // A clock time, so it is also right after the laptop was closed for a while.
            rest.task = Task { [ends, inputs] in
                while ends.timeIntervalSinceNow > 0 {
                    try? await Task.sleep(for: .seconds(min(ends.timeIntervalSinceNow, 30)))
                    if Task.isCancelled { return }
                }
                inputs.yield(.sleepOver)
            }
        }
        host.send(["type": "sleep", "choice": choice, "ends": ends.timeIntervalSince1970 * 1000])
        // The next song is ready in mpv, or not, depending on "End of track".
        prepareNext()
    }

    /// The time is up: the sound fades, then pauses.
    func fallAsleep() {
        // Changed at the last moment, or another device plays by now.
        guard rest.choice > 0 else { return }
        setSleep(0)
        guard isPlaying, rules?.other == nil else { return }
        rest.fade?.cancel()
        rest.fade = Task {
            for step in 1...Self.fadeSteps {
                try? await Task.sleep(for: .seconds(Self.fadeSeconds / Double(Self.fadeSteps)))
                guard !Task.isCancelled else { return }
                rest.level = Double(Self.fadeSteps - step) / Double(Self.fadeSteps)
                applyVolume()
            }
            rest.fade = nil
            if isPlaying, rules?.other == nil { setPlaying(false) }
            rest.level = 1
            applyVolume()
        }
    }

    /// Something was pressed while the sound fades: at full volume again.
    func wake(_ input: Input) {
        guard rest.fade != nil else { return }
        switch input {
        case .play, .playList, .toggle, .next, .previous, .retry, .seek, .jump, .leave:
            rest.fade?.cancel()
            rest.fade = nil
            rest.level = 1
            applyVolume()
        default: break
        }
    }

    /// "End of track": the next song stands at its beginning, paused. With Repeat one, or after the last song, it is the same one.
    func restAtEnd() {
        setSleep(0)
        if repeats != .one, let next = following { index = next }
        guard let current else { return }
        turn += 1
        loading?.cancel()
        forgetSounds()
        sound?.stop()
        (startAt, position, length, problem, isLoading) = (0, 0, current.song.durationSeconds ?? 0, nil, false)
        if shown != current.id { show(current) }
        setPlaying(false)
        sendQueue()
    }
}
