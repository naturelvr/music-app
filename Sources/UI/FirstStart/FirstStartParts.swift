import SwiftUI

/// The wide button at the bottom of the first start's pages: 370 x 50, white, or glass when it is the
/// quiet way on.
struct WideButton: View {
    /// Its top without the keyboard.
    static let top: CGFloat = 770
    static let height: CGFloat = 50
    /// How much higher it stands over the tab bar, without and with the mini player.
    static let overBar: CGFloat = 47
    static let overMiniPlayer: CGFloat = 100
    /// Above the keyboard.
    static let keyboardGap: CGFloat = 24

    static func top(over keyboard: CGFloat?) -> CGFloat {
        keyboard.map { $0 - keyboardGap - height } ?? top
    }

    let title: String
    /// Before the title.
    var picture: String?
    var isQuiet = false
    var isOn = true
    /// Something is on its way: a small wheel instead of the title.
    var isBusy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let picture {
                    Image(picture)
                        .resizable()
                        .frame(width: 20, height: 20)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .tracking(-0.2)
                    .contentTransition(.numericText())
            }
            .opacity(isBusy ? 0 : contentOpacity)
            .overlay { if isBusy { ProgressView().tint(ink) } }
            .foregroundStyle(ink)
            .frame(width: 370, height: Self.height)
            .modifier(WideFill(isQuiet: isQuiet, isOn: isOn))
            .contentShape(.capsule)
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!isOn || isBusy)
        .padding(.leading, 16)
    }

    private var ink: Color { isQuiet ? HomeValues.Colours.textMain : HomeValues.Shelf.retryText }
    /// The picture is coloured, so it fades with the title.
    private var contentOpacity: Double { picture != nil && !isOn ? 0.6 : 1 }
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

/// "Bring your music", "Pick a few artists" and the account pages: 28 bold and the line under it.
struct FirstStartTitle: View {
    let title: String
    let line: String
    var lines = 1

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
                .lineLimit(lines, reservesSpace: true)
                .minimumScaleFactor(0.9)
                .lineSpacing(lines > 1 ? 2 : 0)
                .frame(height: 20 * CGFloat(lines))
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
