import SwiftUI

/// While a song loads (0.26.0, Nikola's choice: the moving bar): a light runs along the progress
/// bar. Reduce Motion: a still, brighter bar.
struct LoadingSweep: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var atEnd = false

    private typealias P = NowPlayingValues.Progress

    var body: some View {
        Group {
            if reduceMotion {
                Color.white.opacity(P.sweepOpacity / 3)
            } else {
                LinearGradient(colors: [.clear, .white.opacity(P.sweepOpacity), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: P.sweepWidth)
                    .offset(x: atEnd ? P.width : -P.sweepWidth)
                    .frame(width: P.width, alignment: .leading)
                    .onAppear {
                        withAnimation(.easeInOut(duration: P.sweepDuration).repeatForever(autoreverses: false)) { atEnd = true }
                    }
            }
        }
        .frame(width: P.width, height: P.height)
        .clipShape(.rect(cornerRadius: P.cornerRadius))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// The same sign where there is no progress bar (mini player, Queue): the pause icon pulses.
    @ViewBuilder
    func loadingPulse(_ active: Bool) -> some View {
        if active {
            phaseAnimator([1.0, 0.35]) { view, opacity in
                view.opacity(opacity)
            } animation: { _ in
                .easeInOut(duration: 0.7)
            }
        } else {
            self
        }
    }
}
