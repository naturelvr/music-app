import SwiftUI

/// The wide button at the bottom of the first start's pages: 370 x 50, white, or glass when it is the
/// quiet way on.
struct WideButton: View {
    /// Its top without the keyboard.
    static let top: CGFloat = 770
    static let height: CGFloat = 50
    /// Above the keyboard.
    static let keyboardGap: CGFloat = 24

    let title: String
    var isQuiet = false
    var isOn = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .tracking(-0.2)
                .contentTransition(.numericText())
                .foregroundStyle(isQuiet ? HomeValues.Colours.textMain : HomeValues.Shelf.retryText)
                .frame(width: 370, height: Self.height)
                .modifier(WideFill(isQuiet: isQuiet, isOn: isOn))
                .contentShape(.capsule)
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!isOn)
        .padding(.leading, 16)
    }
}

private struct WideFill: ViewModifier {
    let isQuiet: Bool
    let isOn: Bool

    func body(content: Content) -> some View {
        if isQuiet {
            content.glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content.background(HomeValues.Colours.textMain.opacity(isOn ? 1 : 0.3), in: .capsule)
        }
    }
}

/// "Skip" at the top right, across from the back button.
struct SkipButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(FirstStartStrings.skip)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(HomeValues.Colours.textMain)
                .frame(width: 62, height: 44)
                .contentShape(.capsule)
                .glassEffect(.regular.interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .offset(x: 324, y: 62)
    }
}

/// "Bring your music" and "Pick a few artists": 28 bold and the line under it.
struct FirstStartTitle: View {
    let title: String
    let line: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 28, weight: .bold))
                .tracking(-0.3)
                .frame(height: 34)
                .accessibilityAddTraits(.isHeader)
            Text(line)
                .font(.system(size: 15))
                .foregroundStyle(HomeValues.Colours.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.9)
                .frame(height: 20)
        }
        .padding(.horizontal, 20)
    }
}

extension View {
    /// A page of 402 x 874 from the screen's top left, as every page.
    func firstStartPage() -> some View {
        frame(width: HomeValues.canvasWidth, height: HomeValues.canvasHeight, alignment: .topLeading)
            .clipped()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .ignoresSafeArea()
            .ignoresSafeArea(.keyboard)
            .foregroundStyle(HomeValues.Colours.textMain)
    }
}
