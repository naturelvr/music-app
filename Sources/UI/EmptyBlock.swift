import SwiftUI

/// A page with nothing on it yet, or that couldn't load: a title, a line and one white button, centred
/// (Home's failure since 0.34.0; the empty pages since 0.53.0). The page places it.
struct EmptyBlock: View {
    let title: String
    let text: String
    var button: String?
    var width: CGFloat = 290
    var action: () -> Void = {}

    /// On the 874 high page.
    static let top: CGFloat = S.failureTop
    private typealias S = HomeValues.Shelf

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.system(size: S.failureTitleSize, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .font(.system(size: S.failureDetailSize))
                .foregroundStyle(HomeValues.Colours.textSecondary)
                .padding(.top, S.failureDetailTop)
                .frame(width: width)
            if let button {
                Button(action: action) {
                    Text(button)
                        .font(.system(size: S.retrySize, weight: .bold))
                        .foregroundStyle(S.retryText)
                        .padding(.horizontal, S.retryPadding)
                        .frame(height: S.retryHeight)
                        .background(HomeValues.Colours.textMain, in: .capsule)
                }
                .buttonStyle(PressScaleStyle())
                .padding(.top, S.retryTop)
            }
        }
        .multilineTextAlignment(.center)
        .frame(width: HomeValues.canvasWidth)
    }
}
