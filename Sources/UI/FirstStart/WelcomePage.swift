import Network
import SwiftUI

/// The first thing on a new phone (0.53.0), and whenever nobody is signed in (0.54.0).
struct WelcomePage: View {
    let forms: AccountForms
    let onEmail: () -> Void

    @State private var isOnline = true

    /// Once, on an iPhone that had music before there were accounts.
    private var isUpdate: Bool { !Account.shared.wasUsed && !Profile.shared.isFirstStart }

    var body: some View {
        ZStack(alignment: .topLeading) {
            HomeBackground()
            Image("ribbon")
                .resizable()
                .frame(width: 236, height: 236)
                .offset(x: 83, y: 170)
                .accessibilityHidden(true)
            Text(verbatim: "Vela")
                .font(.system(size: 44, weight: .bold))
                .tracking(-0.6)
                .frame(width: HomeValues.canvasWidth, height: 52)
                .offset(y: 390)
                .accessibilityAddTraits(.isHeader)
            Text(isUpdate ? AccountStrings.nowNeeded : FirstStartStrings.slogan)
                .font(.system(size: 17))
                .lineSpacing(3.7)
                .multilineTextAlignment(.center)
                .foregroundStyle(HomeValues.Colours.textSecondary)
                .frame(width: HomeValues.canvasWidth)
                .offset(y: 450)
            problem
                .font(.system(size: 14))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
                .frame(width: HomeValues.canvasWidth, height: 38, alignment: .bottom)
                .offset(y: 593)
            WideButton(title: AccountStrings.google, picture: "google", isOn: isOnline, isBusy: forms.busy == .google) {
                Task { await forms.google() }
            }
            .offset(y: 662)
            WideButton(title: AccountStrings.email, isQuiet: true, isOn: isOnline, action: onEmail)
                .opacity(isOnline ? 1 : 0.45)
                .disabled(forms.busy != nil)
                .offset(y: 724)
        }
        .firstStartPage()
        .animation(.easeOut(duration: 0.25), value: isOnline)
        .task {
            for await path in NWPathMonitor() { isOnline = path.status == .satisfied }
        }
    }

    private var problem: Text {
        guard isOnline else { return line(AccountStrings.noConnection, AccountStrings.noConnectionLine) }
        guard let problem = forms.problem.map(AccountStrings.problem) else { return Text(verbatim: "") }
        return line(problem.red, problem.rest)
    }

    private func line(_ red: String, _ rest: String?) -> Text {
        let first = Text(red).foregroundStyle(SettingsValues.Colours.destructive)
        let second = Text(rest.map { " " + $0 } ?? "").foregroundStyle(HomeValues.Colours.textMain.opacity(0.6))
        return Text("\(first)\(second)")
    }
}
