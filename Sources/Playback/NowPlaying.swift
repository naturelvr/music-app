import Foundation
import MediaPlayer
import UIKit

/// Lock screen / Control Center info and the remote commands (lock screen,
/// Control Center, headphones, AirPods). Updated only on events; iOS moves
/// the progress bar itself from the elapsed time and rate.
@MainActor
final class NowPlaying {
    struct Snapshot {
        let entryID: UUID?
        let title: String
        let artist: String?
        let album: String?
        let artworkURL: URL?
        /// What its moving cover is looked for with (0.48.0).
        let coverSource: MovingCoverSource.Song?
        /// The real length, never AVPlayer's doubled one.
        let duration: Double?
        var elapsed: Double
        /// True only while sound is actually playing.
        let playing: Bool
        let playbackState: MPNowPlayingPlaybackState
        let queueIndex: Int?
        let queueCount: Int
        let hasNext: Bool
        /// To the song before, or to another place in this one.
        let canGoBack: Bool
        let hasCurrent: Bool
    }

    /// What the player does for each command. Each returns false if there
    /// was nothing to do (reported to iOS as a failed command).
    struct Handlers: Sendable {
        let play: @MainActor @Sendable () -> Bool
        let pause: @MainActor @Sendable () -> Bool
        let toggle: @MainActor @Sendable () -> Bool
        let next: @MainActor @Sendable () -> Bool
        let previous: @MainActor @Sendable () -> Bool
        let seek: @MainActor @Sendable (Double) -> Bool
        let log: @MainActor @Sendable (String) -> Void
    }

    private static let artworkPixels = 600

    private let center = MPNowPlayingInfoCenter.default()
    private let commands = MPRemoteCommandCenter.shared()
    private var artworkEntry: UUID?
    private var artwork: MPMediaItemArtwork?
    private var artworkImage: UIImage?
    private var artworkTask: Task<Void, Never>?
    private var last: Snapshot?
    private var lastAt = ContinuousClock.now
    private var moving: LockScreenCover?

    init(handlers: Handlers) {
        Self.install(handlers, on: commands)
        moving = LockScreenCover(log: handlers.log) { [weak self] in self?.refresh() }
    }

    /// A picture came in: the same again, with the time as it is by now.
    private func refresh() {
        guard var now = last else { return }
        if now.playing { now.elapsed += (ContinuousClock.now - lastAt).milliseconds / 1000 }
        update(now)
    }

    func update(_ snapshot: Snapshot) {
        last = snapshot
        lastAt = .now
        commands.nextTrackCommand.isEnabled = snapshot.hasNext
        commands.previousTrackCommand.isEnabled = snapshot.canGoBack
        commands.changePlaybackPositionCommand.isEnabled = snapshot.canGoBack && snapshot.duration != nil

        guard snapshot.hasCurrent else {
            artworkTask?.cancel()
            artworkEntry = nil
            artwork = nil
            moving?.follow(nil, entryID: nil) { nil }
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            return
        }

        if snapshot.entryID != artworkEntry {
            artworkEntry = snapshot.entryID
            // In memory already (the next song of a mix, a cover on screen): no empty square meanwhile.
            artworkImage = snapshot.artworkURL.flatMap {
                ArtworkLoader.shared.ready($0, width: Self.artworkPixels, height: Self.artworkPixels)
            }
            artwork = artworkImage.map { Self.makeArtwork(Self.atMostVideoWide($0)) }
            loadArtwork(for: snapshot)
        }
        let entryID = snapshot.entryID
        moving?.follow(snapshot.coverSource, entryID: entryID) { [weak self] in
            self?.artworkEntry == entryID ? self?.artworkImage : nil
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: snapshot.title,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyPlaybackRate: snapshot.playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyPlaybackQueueCount: snapshot.queueCount,
        ]
        if let artist = snapshot.artist { info[MPMediaItemPropertyArtist] = artist }
        if let album = snapshot.album { info[MPMediaItemPropertyAlbumTitle] = album }
        if let duration = snapshot.duration {
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = min(max(snapshot.elapsed, 0), duration)
        } else {
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = max(snapshot.elapsed, 0)
        }
        if let index = snapshot.queueIndex { info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = index }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        if let artwork = moving?.artwork { info[MPNowPlayingInfoProperty3x4AnimatedArtwork] = artwork }
        center.nowPlayingInfo = info
        center.playbackState = snapshot.playbackState
    }

    /// A mix began: the new song's cover is there when its name comes.
    func prepare(_ url: URL?) {
        guard let url else { return }
        Task { _ = await ArtworkLoader.shared.image(for: url, pixels: Self.artworkPixels) }
    }

    private func loadArtwork(for snapshot: Snapshot) {
        artworkTask?.cancel()
        guard let url = snapshot.artworkURL, let entryID = snapshot.entryID else { return }
        artworkTask = Task {
            guard let image = await ArtworkLoader.shared.persistentImage(for: url, width: Self.artworkPixels,
                                                                         height: Self.artworkPixels),
                  !Task.isCancelled, self.artworkEntry == entryID else { return }
            ArtworkLoader.shared.keepCurrent(image, of: url)
            guard image !== self.artworkImage else { return }
            self.artworkImage = image
            self.artwork = Self.makeArtwork(Self.atMostVideoWide(image))
            self.refresh()
        }
    }

    /// A film without its black bars is wider than 16:9: its sides go, so a video keeps its shape on the
    /// lock screen (0.39.0).
    private static func atMostVideoWide(_ image: UIImage) -> UIImage {
        guard let full = image.cgImage else { return image }
        let width = (Double(full.height) * 16 / 9).rounded()
        let side = ((Double(full.width) - width) / 2).rounded(.down)
        guard side >= 1, let middle = full.cropping(to: CGRect(x: side, y: 0, width: width, height: Double(full.height))) else {
            return image
        }
        return UIImage(cgImage: middle)
    }

    /// iOS calls the request handler off the main thread; a handler tied to the
    /// main actor crashes there under Swift 6. Built outside the actor, it only
    /// returns the already-decoded image.
    private nonisolated static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
    }

    // MARK: Remote commands

    /// Nonisolated, so the handlers aren't tied to the main actor: iOS may call
    /// them from another thread, which would crash a main-actor closure.
    private nonisolated static func install(_ handlers: Handlers, on commands: MPRemoteCommandCenter) {
        func on(_ command: MPRemoteCommand, _ name: String, _ action: @escaping @MainActor @Sendable () -> Bool) {
            command.isEnabled = true
            command.addTarget { _ in
                onMain {
                    handlers.log("Remote: \(name)")
                    return action()
                }
            }
        }
        on(commands.playCommand, "play", handlers.play)
        on(commands.pauseCommand, "pause", handlers.pause)
        on(commands.togglePlayPauseCommand, "play/pause", handlers.toggle)
        on(commands.nextTrackCommand, "next", handlers.next)
        on(commands.previousTrackCommand, "previous", handlers.previous)

        commands.changePlaybackPositionCommand.isEnabled = false
        commands.changePlaybackPositionCommand.addTarget { event in
            let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime ?? 0
            return onMain {
                handlers.log(String(format: "Remote: seek to %.1f s", position))
                return handlers.seek(position)
            }
        }

        // No buttons that would do nothing.
        for command in [commands.skipForwardCommand, commands.skipBackwardCommand,
                        commands.seekForwardCommand, commands.seekBackwardCommand,
                        commands.changeRepeatModeCommand, commands.changeShuffleModeCommand,
                        commands.changePlaybackRateCommand, commands.ratingCommand,
                        commands.likeCommand, commands.dislikeCommand, commands.bookmarkCommand] {
            command.isEnabled = false
        }
    }

    /// Command handlers run on the main thread; if not, the action is moved there.
    private nonisolated static func onMain(_ action: @escaping @MainActor @Sendable () -> Bool) -> MPRemoteCommandHandlerStatus {
        if Thread.isMainThread {
            return MainActor.assumeIsolated { action() } ? .success : .commandFailed
        }
        DispatchQueue.main.async { MainActor.assumeIsolated { _ = action() } }
        return .success
    }
}
