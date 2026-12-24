import SwiftUI

/// Progress bar and times. As on iOS's lock screen (0.39.0): a touch thickens the bar and moves nothing,
/// sliding moves the song from where it is, a tap does nothing (`ProgressSlide`). The fill runs with the
/// music; the times look at the clock twice a second. While the DJ mixes, the played part glows and says so
/// (0.48.0).
struct ProgressScrubber: View {
    let player: Player
    /// Fill and times, from the cover (0.35.0).
    let highlight: Color
    /// Music plays and somebody sees the bar: the fill moves with it. Otherwise it is looked at twice a
    /// second, as the times.
    let smooth: Bool
    let onHeld: (Bool) -> Void

    private typealias P = NowPlayingValues.Progress
    private typealias T = NowPlayingValues.Times

    @State private var slide: ProgressSlide?
    /// Goes back by itself, also when iOS takes the touch away.
    @GestureState private var touched = false
    /// At a song change the bar glides to its new place (0.37.1). A box: written while drawing.
    @State private var glide = GlideBox()
    /// While it glides, the bar is drawn 60 times a second.
    @State private var gliding = false
    /// After release, shown until the player has caught up, so the bar doesn't jump back.
    @State private var pendingSeek: PendingSeek?

    private struct PendingSeek {
        let song: UUID?
        let fraction: Double
        let at: Date
    }

    private final class GlideBox {
        var value = ProgressGlide()
    }

    /// Both songs sound.
    private var isMixing: Bool { player.mixing.map { $0.part != .ahead } ?? false }

    /// The finger on the bar. The song changed under it: no longer.
    private var held: ProgressSlide? {
        guard let slide, slide.song == player.shownEntry?.id else { return nil }
        return slide
    }

    /// While the song loads: the length from the list.
    private var length: Double { player.shownDuration ?? player.shownSong?.durationSeconds ?? 0 }

    /// Where the bar should be, 0...1.
    private var fraction: Double {
        if let held { return held.fraction }
        let duration = length
        guard duration > 0 else { return 0 }
        let live = min(max(player.shownSeconds / duration, 0), 1)
        if let pending = pendingSeek, pending.song == player.shownEntry?.id, -pending.at.timeIntervalSinceNow < 2,
           abs(live - pending.fraction) * duration > 1.5 {
            return pending.fraction
        }
        return live
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let problem = player.problem
            let duration = length
            let seconds = duration > 0 ? fraction * duration : player.shownSeconds
            ZStack(alignment: .topLeading) {
                MixGlow(colour: highlight, isOn: isMixing, runs: smooth, fraction: shownFraction)
                bar
                if player.showsLoading, problem == nil, player.mixing == nil {
                    LoadingSweep().offset(x: P.x, y: P.y)
                }
                times(seconds: seconds, duration: duration, problem: problem)
                MixingLabel(isOn: isMixing && problem == nil, runs: smooth)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Song position")
            .accessibilityValue(problem.map(PlaybackStrings.sentence) ?? "\(formatLength(seconds)) of \(formatLength(duration))"
                + (isMixing ? ", \(PlaybackStrings.mixing)" : ""))
        }
        .task(id: player.shownEntry?.id) {
            gliding = true
            try? await Task.sleep(for: .seconds(ProgressGlide.duration + 0.05))
            if !Task.isCancelled { gliding = false }
        }
    }

    /// Grows around its centre line (y 654 + 3.5).
    private var bar: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(NowPlayingValues.Colours.progressTrack)
            fill
            MixLight(isOn: isMixing, runs: smooth, fraction: shownFraction)
        }
        // Only the height is animated, not the song's place.
        .animation(.easeOut(duration: P.heldChange)) {
            $0.modifier(BarHeight(height: held == nil ? P.height : P.heldHeight))
        }
        .frame(width: P.width, height: P.hitHeight)
        .contentShape(.rect)
        .gesture(touch)
        .onChange(of: touched) { _, touched in
            if !touched { slide = nil }
            onHeld(touched)
        }
        .offset(x: P.x, y: P.y + (P.height - P.hitHeight) / 2)
    }

    /// Slides out from the left inside the bar: round at both ends from the first second.
    private var fill: some View {
        TimelineView(.animation(minimumInterval: gliding ? nil : 1 / P.maxFramesPerSecond, paused: !smooth && !gliding)) { _ in
            let shown = shownFraction()
            Capsule()
                .fill(highlight)
                .animation(.easeInOut(duration: NowPlayingValues.Motion.highlightFade), value: highlight)
                .offset(x: P.width * (shown - 1))
        }
    }

    private func shownFraction() -> Double {
        glide.value.fraction(
            song: player.shownEntry?.id, live: fraction, now: Date.now.timeIntervalSinceReferenceDate,
            ease: { CubicBezier.value($0, x1: 0.4, y1: 0, x2: 0.2, y2: 1) })
    }

    private func times(seconds: Double, duration: Double, problem: PlaybackProblem?) -> some View {
        let isDimmed = held == nil && problem == nil
        return HStack {
            if let problem {
                Text(PlaybackStrings.sentence(problem))
                    .foregroundStyle(NowPlayingValues.Colours.textMain)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            } else {
                Text(formatLength(seconds))
                Spacer(minLength: 0)
                Text("-" + formatLength(max(duration - seconds.rounded(.down), 0)))
            }
        }
        .animation(.easeOut(duration: T.heldFade).delay(isDimmed ? T.heldFadeBackDelay : 0)) {
            $0.opacity(isDimmed ? T.opacity : 1)
        }
        .animation(.easeInOut(duration: NowPlayingValues.Mixing.textFade)) {
            $0.opacity(isDimmed && isMixing ? NowPlayingValues.Mixing.timesOpacity / T.opacity : 1)
        }
        .font(.system(size: T.fontSize, weight: T.fontWeight))
        .foregroundStyle(highlight)
        .animation(.easeInOut(duration: NowPlayingValues.Motion.highlightFade), value: highlight)
        .frame(width: NowPlayingValues.canvasWidth - T.leftX - T.rightInset, height: T.lineHeight)
        .offset(x: T.leftX, y: T.y)
        .allowsHitTesting(false)
    }

    private var touch: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touched) { _, touched, _ in touched = true }
            .onChanged { value in
                if slide == nil {
                    slide = ProgressSlide(song: player.shownEntry?.id, fraction: fraction,
                                          length: player.shownDuration ?? 0, finger: value.location.x)
                }
                slide?.move(to: value.location.x, width: P.width)
            }
            .onEnded { _ in
                if let held, let target = held.target {
                    player.seek(to: target)
                    pendingSeek = PendingSeek(song: held.song, fraction: held.fraction, at: .now)
                }
                slide = nil
            }
    }
}

/// Every step between the thin and the thick bar is laid out, so what is inside keeps its round ends.
private struct BarHeight: ViewModifier, Animatable {
    var height: CGFloat

    nonisolated var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }

    func body(content: Content) -> some View {
        content
            .frame(width: NowPlayingValues.Progress.width, height: height)
            .clipShape(.capsule)
    }
}
