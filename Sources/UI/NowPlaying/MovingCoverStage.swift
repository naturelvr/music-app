import Observation
import UIKit

/// Shows an album's moving cover in the player (0.46.0): sharp as the big cover, blurred behind lyrics and
/// queue. Both follow one clock, so opening, closing and changing between lyrics and queue never starts it over.
@MainActor
@Observable
final class MovingCoverStage {
    struct Scene: Equatable {
        /// Nil: only the still cover.
        let cover: MovingCover?
        let style: MovingCoverStyle
        /// The song plays and somebody looks.
        let runs: Bool
        /// Lyrics or queue are open.
        let isBehind: Bool
        /// The still cover's brightness, 0 to 1.
        let brightness: Double
    }

    private typealias M = LyricsValues.MovingCover

    private(set) var coverLayers: [CALayer] = []
    private(set) var showsCover = false
    private(set) var coverFade = NowPlayingValues.Motion.coverBlend
    private(set) var blurLayers: [CALayer] = []
    private(set) var showsBlur = false

    @ObservationIgnored var note: (String) -> Void = { _ in }
    @ObservationIgnored private var scene: Scene?
    @ObservationIgnored private var shown: MovingCover?
    @ObservationIgnored private var decks: MovingCoverDecks?
    @ObservationIgnored private var frames: MovingFrames?
    @ObservationIgnored private var overlap: Double = 0
    /// Seconds into the loop, while it moves behind lyrics or queue.
    @ObservationIgnored private var position: Double = 0
    @ObservationIgnored private var clock: FrameClock?
    @ObservationIgnored private var changing: Task<Void, Never>?
    /// The old one fades out; until then nothing is removed.
    @ObservationIgnored private var isLeaving = false
    @ObservationIgnored private var fadedOut = ContinuousClock.now
    @ObservationIgnored private var isFailureNoted = false

    func update(_ new: Scene) {
        let old = scene
        scene = new
        if new.cover?.albumID != old?.cover?.albumID || new.style != old?.style {
            change()
        } else if new.isBehind != old?.isBehind {
            turn()
        }
        run()
    }

    /// The player closes.
    func close() {
        changing?.cancel()
        decks?.setRunning(false)
        clock?.stop()
        clock = nil
        // Should it come back after all, `update` begins from nothing.
        scene = nil
    }

    // MARK: Another cover

    private func change() {
        changing?.cancel()
        isLeaving = true
        if showsCover || showsBlur { fadedOut = .now + .seconds(NowPlayingValues.Motion.coverBlend) }
        coverFade = NowPlayingValues.Motion.coverBlend
        showsCover = false
        showsBlur = false
        changing = Task {
            try? await Task.sleep(until: fadedOut, clock: .continuous)
            guard !Task.isCancelled else { return }
            unload()
            await load()
        }
    }

    private func unload() {
        decks?.setRunning(false)
        decks = nil
        frames = nil
        shown = nil
        coverLayers = []
        blurLayers = []
        position = 0
        isLeaving = false
        run()
    }

    private func load() async {
        guard let scene, let cover = scene.cover else { return }
        let frames = await cover.frames(for: scene.style)
        guard !Task.isCancelled else { return }
        shown = cover
        isFailureNoted = false
        overlap = MovingLoop.overlap(jumps: cover.info.jumps, duration: cover.info.duration)
        let decks = MovingCoverDecks(cover, overlap: overlap)
        self.decks = decks
        coverLayers = decks.layers
        if let frames {
            self.frames = frames
            let layer = CALayer()
            layer.contentsGravity = .resizeAspectFill
            blurLayers = [layer]
            drawBlur()
            showsBlur = true
        } else if scene.style != .still {
            note("Moving cover \(cover.albumID): its blurred copy isn't readable")
        }
        run()
    }

    // MARK: Moving

    /// Lyrics or queue open or close. Still: the cover waits where it is.
    private func turn() {
        guard let scene, let decks, frames != nil else { return }
        if scene.isBehind {
            if decks.isReady { position = decks.position }
            showsCover = false
            drawBlur()
        } else {
            coverFade = M.returnFade
            decks.go(to: position)
        }
    }

    private func run() {
        guard let scene else { return }
        decks?.setRunning(scene.runs && !scene.isBehind)
        if needsClock {
            guard clock == nil else { return }
            let clock = FrameClock(framesPerSecond: M.framesPerSecond) { [weak self] in self?.frame($0) ?? false }
            self.clock = clock
            clock.start()
        } else {
            clock?.stop()
            clock = nil
        }
    }

    private var needsClock: Bool {
        guard let scene, let decks else { return false }
        return !decks.isSettled || scene.runs && (scene.isBehind ? frames != nil : decks.isReady)
    }

    /// Returns false when there is nothing left to do.
    private func frame(_ seconds: Double) -> Bool {
        guard let scene, let decks, let shown else {
            clock = nil
            return false
        }
        if scene.runs, scene.isBehind, frames != nil {
            position = MovingLoop.advance(position, by: seconds, duration: shown.info.duration, overlap: overlap)
            drawBlur()
        }
        decks.tick()
        if let failure = decks.failure, !isFailureNoted {
            isFailureNoted = true
            note("Moving cover \(shown.albumID) can't play: \(failure)")
        }
        if decks.isReady, !showsCover, !isLeaving, !scene.isBehind || frames == nil { showsCover = true }
        guard needsClock else {
            clock = nil
            return false
        }
        return true
    }

    // MARK: Behind lyrics and queue

    private func drawBlur() {
        guard let scene, let frames, let layer = blurLayers.first else { return }
        // Soft is never brighter than the still blurred cover.
        let limit = scene.style == .soft ? scene.brightness * LyricsValues.Cover.brightness : 1
        let pixels = frames.picture(at: position, overlap: overlap, limit: limit)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = Self.image(pixels, width: frames.width, height: frames.height)
        CATransaction.commit()
    }

    private static func image(_ pixels: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
