import SwiftUI

/// The played part of the progress bar while the DJ mixes (0.48.0, `NowPlayingValues.Mixing`): it glows and a
/// light runs through it. With Reduce Motion it only glows.
struct MixGlow: View {
    let colour: Color
    let isOn: Bool
    /// Somebody sees it.
    let runs: Bool
    let fraction: @MainActor () -> Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private typealias M = NowPlayingValues.Mixing
    private typealias P = NowPlayingValues.Progress

    var body: some View {
        ZStack {
            if isOn {
                TimelineView(.animation(minimumInterval: 1 / P.maxFramesPerSecond, paused: !runs)) { context in
                    let breath = reduceMotion ? 0 : MixClock.breath(at: context.date)
                    glow(width: max(P.width * fraction(), P.height))
                        .brightness(M.glowBrighter * breath)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: M.barFade), value: isOn)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func glow(width: CGFloat) -> some View {
        ZStack {
            ForEach(M.glow.indices, id: \.self) { index in
                Capsule()
                    .fill(colour)
                    .shadow(color: colour.opacity(M.glow[index].opacity), radius: M.glow[index].radius)
            }
        }
        .frame(width: width, height: P.height)
        .frame(width: P.width, alignment: .leading)
        .offset(x: P.x, y: P.y)
    }
}

/// The light that runs through the played part. Lies inside the bar, which cuts it off.
struct MixLight: View {
    let isOn: Bool
    let runs: Bool
    let fraction: @MainActor () -> Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private typealias M = NowPlayingValues.Mixing
    private typealias P = NowPlayingValues.Progress

    var body: some View {
        ZStack(alignment: .leading) {
            if isOn, !reduceMotion {
                TimelineView(.animation(paused: !runs)) { context in
                    let played = P.width * fraction()
                    let light = played * M.lightShare
                    let way = CubicBezier.value(MixClock.phase(at: context.date), x1: 0.4, y1: 0, x2: 0.6, y2: 1)
                    LinearGradient(colors: [.white.opacity(0), .white, .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
                        .frame(width: light)
                        .offset(x: light * (M.lightFrom + (M.lightTo - M.lightFrom) * way))
                        .frame(width: played, alignment: .leading)
                        .clipShape(.capsule)
                }
                .transition(.opacity)
            }
        }
        .frame(width: P.width, alignment: .leading)
        .animation(.easeInOut(duration: M.barFade), value: isOn)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// "Mixing" between the times.
struct MixingLabel: View {
    let isOn: Bool
    let runs: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private typealias M = NowPlayingValues.Mixing
    private typealias T = NowPlayingValues.Times

    var body: some View {
        ZStack {
            if isOn {
                TimelineView(.animation(paused: !runs || reduceMotion)) { context in
                    Text(PlaybackStrings.mixing)
                        .font(.system(size: T.fontSize, weight: M.fontWeight))
                        .foregroundStyle(shine(at: reduceMotion ? 0 : MixClock.phase(at: context.date)))
                        .shadow(color: .white.opacity(M.textGlow.opacity), radius: M.textGlow.radius)
                }
                .transition(AnyTransition.opacity.combined(with: .offset(y: M.rise)))
            }
        }
        .frame(width: NowPlayingValues.canvasWidth, height: T.lineHeight)
        .animation(.easeInOut(duration: M.textFade), value: isOn)
        .offset(y: M.y)
        .allowsHitTesting(false)
    }

    /// Three times as wide as the word, white with a darker place in the middle that passes from left to right.
    private func shine(at phase: Double) -> LinearGradient {
        let start = -2 * (1 - phase)
        return LinearGradient(stops: [
            .init(color: .white, location: 0.38),
            .init(color: .white.opacity(M.shine), location: 0.5),
            .init(color: .white, location: 0.62),
        ], startPoint: UnitPoint(x: start, y: 0.5), endPoint: UnitPoint(x: start + 3, y: 0.5))
    }
}

/// One clock for all of it.
private enum MixClock {
    /// 0 to 1, once a round.
    static func phase(at date: Date) -> Double {
        let round = NowPlayingValues.Mixing.round
        return date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: round) / round
    }

    /// 0 to 1 and back, over two rounds.
    static func breath(at date: Date) -> Double {
        (1 - cos(date.timeIntervalSinceReferenceDate / NowPlayingValues.Mixing.round * .pi)) / 2
    }
}
