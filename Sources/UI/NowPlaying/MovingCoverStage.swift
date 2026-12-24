import Observation
import UIKit

/// Shows an album's moving cover in the player (0.46.0): sharp as the big cover, blurred behind lyrics and
/// queue, and below itself in Glass and Full screen (0.47.0). Both follow one clock, so opening, closing and
/// changing between lyrics and queue never starts it over.
@MainActor
@Observable
final class MovingCoverStage {
    struct Scene: Equatable {
        /// Nil: only the still cover.
        let cover: MovingCover?
        let style: MovingCoverStyle
        let look: PlayerLook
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
    private(set) var blurFade = NowPlayingValues.Motion.coverBlend
    /// The old one was on a long way out and has to go now (0.48.0).
    private(set) var isCut = false
    /// The cover shown now fills the screen.
    private(set) var isFull = false

    @ObservationIgnored var note: (String) -> Void = { _ in }
    /// Seconds the old one takes to go: longer in a mix.
    @ObservationIgnored var blend = NowPlayingValues.Motion.coverBlend {
        didSet { if blend < oldValue { cut() } }
    }
    @ObservationIgnored private var scene: Scene?
    @ObservationIgnored private var shown: MovingCover?
    @ObservationIgnored private var decks: MovingCoverDecks?
    @ObservationIgnored private var frames: MovingFrames?
    @ObservationIgnored private var overlap: Double = 0
    /// Where the whole video takes over from the first seconds (0.47.0).
    @ObservationIgnored private var takeover: Double = 0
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
        if new.cover?.albumID != old?.cover?.albumID || new.style != old?.style || new.look != old?.look {
            change()
        } else if new.cover != old?.cover {
            // The rest of the video is here. While another cover still fades out, `shown` is that one.
            if !isLeaving, shown?.isStart == true, decks?.isReady == true { goOn() } else { change() }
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
        if showsCover || showsBlur { fadedOut = .now + .seconds(blend) }
        coverFade = blend
        blurFade = blend
        showsCover = false
        showsBlur = false
        waitThenLoad()
    }

    private func cut() {
        let quick = ContinuousClock.now + .seconds(NowPlayingValues.Motion.coverBlend)
        guard isLeaving, fadedOut > quick else { return }
        fadedOut = quick
        isCut = true
        changing?.cancel()
        waitThenLoad()
    }

    private func waitThenLoad() {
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
        isFull = false
        isLeaving = false
        isCut = false
        coverFade = NowPlayingValues.Motion.coverBlend
        blurFade = NowPlayingValues.Motion.coverBlend
        run()
    }

    private func load() async {
        guard let scene, let cover = scene.cover else { return }
        let frames = await cover.frames(for: scene.style)
        guard !Task.isCancelled else { return }
        let decks = MovingCoverDecks(cover, overlap: MovingLoop.overlap(jumps: cover.info.jumps, duration: cover.info.duration))
        isFull = scene.look == .full
        put(decks, cover, frames)
        run()
    }

    private func put(_ decks: MovingCoverDecks, _ cover: MovingCover, _ frames: MovingFrames?) {
        shown = cover
        isFailureNoted = false
        overlap = MovingLoop.overlap(jumps: cover.info.jumps, duration: cover.info.duration)
        self.decks = decks
        coverLayers = decks.layers
        guard let scene, scene.style != .still, !cover.isStart else { return }
        guard let frames else { return note("Moving cover \(cover.albumID): its blurred copy isn't readable") }
        self.frames = frames
        let layer = CALayer()
        layer.contentsGravity = .resize
        blurLayers = [layer]
        drawBlur()
        showsBlur = true
    }

    /// The first seconds are on screen: the whole video takes over in the same place, without a fade.
    private func goOn() {
        changing?.cancel()
        changing = Task {
            guard let cover = scene?.cover, let style = scene?.style else { return }
            let frames = await cover.frames(for: style)
            let whole = MovingCoverDecks(cover, overlap: MovingLoop.overlap(jumps: cover.info.jumps, duration: cover.info.duration))
            guard !Task.isCancelled, let playing = decks else { return }
            // Below the one on screen, so that its picture is there when that one goes.
            coverLayers = whole.layers + playing.layers
            aim(whole)
            while !Task.isCancelled, !isWholeReady(whole) { try? await Task.sleep(for: .milliseconds(15)) }
            guard !Task.isCancelled, let old = decks else { return }
            position = old.position
            old.setRunning(false)
            put(whole, cover, frames)
            if scene?.isBehind == true || !whole.isReady { showsCover = false }
            run()
        }
    }

    /// It has to be there a moment before the picture on screen is.
    private func aim(_ whole: MovingCoverDecks) {
        takeover = min((decks?.position ?? 0) + Self.takeoverLead, shown?.info.duration ?? 0)
        whole.go(to: takeover)
    }

    /// Ready, and the picture on screen has come to the same place.
    private func isWholeReady(_ whole: MovingCoverDecks) -> Bool {
        whole.tick()
        guard whole.isReady, let old = decks else { return whole.isSettled }
        guard scene?.runs == true, scene?.isBehind == false else { return true }
        let now = old.position
        // Too late for this place: the next one.
        if now > takeover + 0.1 { aim(whole) }
        return whole.isReady && (now >= takeover - 0.02 || old.isWaiting)
    }

    private static let takeoverLead: Double = 0.7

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
        // Below the cover it goes with it.
        if scene.runs, !scene.isBehind, scene.look != .colour, frames != nil, decks.isReady {
            position = decks.position
            drawBlur()
        }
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
        // Soft is never brighter than the still blurred cover, and neither is too bright for the text.
        let limit = min(scene.style == .soft ? scene.brightness * LyricsValues.Cover.brightness : 1, B.brightest)
        let pixels = frames.picture(at: position, overlap: overlap, limit: limit)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if isFull {
            layer.contentsRect = CGRect(x: (1 - B.fullWidth) / 2, y: 0, width: B.fullWidth, height: 1)
            layer.contents = CoverSoftener.cgImage(pixels, width: frames.width, height: frames.height)
        } else if let whole = MovingFrames.extended(pixels, width: frames.width, height: frames.height, to: B.rows) {
            layer.contentsRect = CGRect(x: 0, y: 0, width: 1, height: B.shownRows / CGFloat(B.rows))
            layer.contents = CoverSoftener.cgImage(whole, width: frames.width, height: B.rows)
        }
        CATransaction.commit()
    }

    private typealias B = LyricsValues.Backdrop
}
