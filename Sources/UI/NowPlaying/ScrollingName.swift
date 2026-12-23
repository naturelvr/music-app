import SwiftUI

/// A song name on one line. Too long for its place, it runs past (0.39.0, `NameScroll`); with Reduce Motion
/// it ends in "…". Only where one song shows: the player and the mini player, never in lists.
struct ScrollingName: View {
    let text: String
    /// Somebody can see it.
    let runs: Bool

    var body: some View {
        // Another name starts from its beginning.
        NameRunner(text: text, runs: runs).id(text)
    }
}

private struct NameRunner: View {
    let text: String
    let runs: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The width there is, and the name's own.
    @State private var room: CGFloat = 0
    @State private var length: CGFloat = 0
    /// Since when the name moves; nil while it stands.
    @State private var movingSince: Date?

    private struct Run: Hashable {
        let length: CGFloat
        let moves: Bool
    }

    private var isLong: Bool { !reduceMotion && NameScroll.isLong(length, room: room) }

    var body: some View {
        Text(text)
            .lineLimit(1)
            .truncationMode(.tail)
            .opacity(isLong ? 0 : 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
            .background(alignment: .leading) {
                Text(text)
                    .fixedSize()
                    .hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { length = $0 }
            }
            .overlay(alignment: .leading) {
                if isLong { moving }
            }
            .task(id: Run(length: length, moves: runs && isLong)) { await run() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
            .accessibilityAddTraits(.isStaticText)
    }

    private var moving: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: movingSince == nil)) { context in
            let shift = movingSince.map { since in
                NameScroll.shift(after: context.date.timeIntervalSince(since), length: length) {
                    CubicBezier.value($0, x1: 0.12, y1: 0, x2: 0.88, y2: 1)
                }
            } ?? 0
            HStack(spacing: CGFloat(NameScroll.gap)) {
                Text(text)
                Text(text)
            }
            .fixedSize()
            .offset(x: -shift)
            .frame(width: room, alignment: .leading)
            .mask { edges(left: CGFloat(NameScroll.leftEdge(shift: shift, length: length))) }
        }
    }

    private func edges(left: CGFloat) -> some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: left)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: CGFloat(NameScroll.rightEdge))
        }
    }

    private func run() async {
        movingSince = nil
        guard runs, isLong else { return }
        while true {
            try? await Task.sleep(for: .seconds(NameScroll.wait))
            guard !Task.isCancelled else { return }
            movingSince = .now
            try? await Task.sleep(for: .seconds(NameScroll.duration(length)))
            guard !Task.isCancelled else { return }
            // The copy stands where the name began.
            movingSince = nil
        }
    }
}
