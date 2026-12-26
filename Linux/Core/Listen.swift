import Foundation

/// Listening to a version before picking it ("Which one is it?" in Import), as `Sources/Import/SongPreview.swift` on the iPhone. The
/// queue isn't touched: the song that plays is paused meanwhile and goes on when the window closes.
extension Engine {
    struct Listening {
        /// Made when the first version is played.
        var sound: Sound?
        /// The version that plays or is loading; "": none.
        var id = ""
        var loading: Task<Void, Never>?
        var pausedQueue = false
    }

    /// The same one again stops it.
    func listen(to id: String) {
        let wasOn = listening.id == id
        endListening()
        guard !wasOn else { return }
        listening.id = id
        if isPlaying, rules?.other == nil {
            setPlaying(false)
            listening.pausedQueue = true
        }
        sendListening(isLoading: true)
        listening.loading = Task {
            let link = try? await links.link(for: id)
            guard !Task.isCancelled, listening.id == id else { return }
            if listening.sound == nil {
                let inputs = inputs
                listening.sound = Sound { inputs.yield(.listeningSound($0)) }
            }
            guard let link, let other = listening.sound else { return endListening() }
            other.isEven = sound?.isEven ?? true
            other.setVolume(heardVolume)
            if let output = sound?.outputs().first(where: \.isChosen) { other.setOutput(output.name) }
            if other.play(link) == nil { endListening() }
        }
    }

    /// The window closed: the song from before goes on.
    func listeningOver() {
        endListening()
        if listening.pausedQueue, !isPlaying, current != nil { setPlaying(true) }
        listening.pausedQueue = false
    }

    /// The person started the queue again (the keyboard's keys, the desktop).
    func queueStarted() {
        guard isPlaying, listening.id != "" || listening.pausedQueue else { return }
        listening.pausedQueue = false
        endListening()
    }

    func heardListening(_ event: Sound.Event) {
        switch event {
        case .plays: if listening.id != "" { sendListening(isLoading: false) }
        case .finished, .failed: endListening()
        default: break
        }
    }

    private func endListening() {
        guard listening.id != "" else { return }
        listening.loading?.cancel()
        listening.sound?.stop()
        listening.id = ""
        sendListening(isLoading: false)
    }

    private func sendListening(isLoading: Bool) { host.send(["type": "listening", "id": listening.id, "isLoading": isLoading]) }
}
