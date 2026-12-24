import SwiftUI

/// The first thing on a new phone (0.53.0).
struct WelcomePage: View {
    let onNext: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            HomeBackground()
            Image("ribbon")
                .resizable()
                .frame(width: 236, height: 236)
                .offset(x: 83, y: 200)
                .accessibilityHidden(true)
            Text(verbatim: "Vela")
                .font(.system(size: 44, weight: .bold))
                .tracking(-0.6)
                .frame(width: HomeValues.canvasWidth, height: 52)
                .offset(y: 420)
                .accessibilityAddTraits(.isHeader)
            Text(FirstStartStrings.slogan)
                .font(.system(size: 17))
                .foregroundStyle(HomeValues.Colours.textSecondary)
                .frame(width: HomeValues.canvasWidth, height: 24)
                .offset(y: 478)
            WideButton(title: FirstStartStrings.getStarted, action: onNext)
                .offset(y: WideButton.top)
        }
        .firstStartPage()
    }
}
