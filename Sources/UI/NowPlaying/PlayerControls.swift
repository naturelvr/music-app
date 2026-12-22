import SwiftUI

/// Previous, play / pause and next (0.35.0). A tap flashes a soft circle behind the icon;
/// previous and next also dip.
struct PlayerControlButton<Icon: View & SendableMetatype>: View {
    let label: String
    /// Previous and next: the icon shrinks a little and comes back.
    var dips = false
    let action: () -> Void
    @ViewBuilder let icon: () -> Icon

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var taps = 0

    private typealias M = NowPlayingValues.Motion
    private typealias T = NowPlayingValues.Transport

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            icon()
                .foregroundStyle(NowPlayingValues.Colours.transportIcons)
                .keyframeAnimator(initialValue: CGFloat(1), trigger: taps) { view, scale in
                    view.scaleEffect(scale)
                } keyframes: { _ in
                    CubicKeyframe(dips && !reduceMotion ? M.dipScale : 1, duration: M.dipDown)
                    SpringKeyframe(1, duration: M.swapResponse,
                                   spring: Spring(response: M.swapResponse, dampingRatio: M.swapDamping))
                }
                .background {
                    Circle()
                        .fill(.white)
                        .frame(width: M.flashSize, height: M.flashSize)
                        .keyframeAnimator(initialValue: 0.0, trigger: taps) { view, opacity in
                            view.opacity(opacity)
                        } keyframes: { _ in
                            LinearKeyframe(M.flashOpacity, duration: M.flashIn)
                            LinearKeyframe(0, duration: M.flashOut)
                        }
                }
                .frame(width: T.hitWidth, height: T.hitHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
