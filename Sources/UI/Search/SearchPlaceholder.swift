import SwiftUI

/// Grey rows while the first search loads (0.26.0), pulsing like Home's shelves.
struct SearchPlaceholder: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lit = false

    private typealias V = SearchValues
    private typealias S = HomeValues.Shelf

    /// Title and subtitle bar widths, one pair per row.
    private static let widths: [(title: CGFloat, subtitle: CGFloat)] = [
        (150, 96), (190, 120), (120, 84), (170, 110), (140, 96), (200, 130), (130, 90), (160, 104), (180, 116),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: V.Results.gap) {
            ForEach(Self.widths.indices, id: \.self) { index in
                HStack(spacing: V.Row.coverGap) {
                    bar(width: V.Row.coverSize, height: V.Row.coverSize, radius: V.Row.coverRadius)
                    VStack(alignment: .leading, spacing: 9) {
                        bar(width: Self.widths[index].title, height: 12, radius: 6)
                        bar(width: Self.widths[index].subtitle, height: 10, radius: 5)
                    }
                }
                .frame(height: V.Row.height)
            }
        }
        .padding(.leading, V.Row.paddingLeft)
        .padding(.top, V.Results.marginTop)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(reduceMotion ? 0.8 : (lit ? 1 : S.skeletonDimOpacity))
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: S.skeletonPulse / 2).repeatForever(autoreverses: true)) { lit = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SearchStrings.searching)
    }

    private func bar(width: CGFloat, height: CGFloat, radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius).fill(Color.white.opacity(S.skeletonFill)).frame(width: width, height: height)
    }
}
