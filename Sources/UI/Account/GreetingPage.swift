import SwiftUI

/// "Hi, Nikola", while the library loads (0.54.0).
struct GreetingPage: View {
    private var account: Account { .shared }

    var body: some View {
        let name = Profile.shared.name
        ZStack(alignment: .topLeading) {
            HomeBackground()
            ProfilePicture(size: 108, letterSize: 44)
                .offset(x: 147, y: 280)
                .accessibilityHidden(true)
            Text(name.map { AccountStrings.hi($0) } ?? AccountStrings.hi)
                .font(.system(size: 26, weight: .bold))
                .tracking(-0.3)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 24)
                .frame(width: HomeValues.canvasWidth, height: 32)
                .offset(y: 410)
                .accessibilityAddTraits(.isHeader)
            Capsule()
                .fill(.white.opacity(0.14))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(AppAccent.color)
                        .frame(width: 200 * account.progress)
                }
                .clipShape(.capsule)
                .frame(width: 200, height: 4)
                .offset(x: 101, y: 464)
                .accessibilityElement()
                .accessibilityLabel(AccountStrings.loading)
                .accessibilityValue(account.progress.formatted(.percent.precision(.fractionLength(0))))
            if let problem = account.greetingProblem.map(AccountStrings.problem) {
                VStack(spacing: 14) {
                    Text([problem.red, problem.rest].compactMap { $0 }.joined(separator: " "))
                        .font(.system(size: 14))
                        .foregroundStyle(HomeValues.Colours.textMain.opacity(0.6))
                        .multilineTextAlignment(.center)
                    Button { account.loadLibrary() } label: {
                        Text(AccountStrings.tryAgain)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(AppAccent.color)
                            .contentShape(Rectangle().inset(by: -12))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 40)
                .frame(width: HomeValues.canvasWidth)
                .offset(y: 488)
                .transition(.opacity)
            }
        }
        .firstStartPage()
    }
}
