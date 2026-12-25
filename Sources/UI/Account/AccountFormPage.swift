import SwiftUI

/// The account pages with something to type (0.54.0): title, line, the rows, what is wrong with them, a link,
/// and the wide button over the keyboard.
struct AccountFormPage<Rows: View>: View {
    let title: String
    let line: String
    var lines = 1
    /// Under the rows while nothing is wrong.
    var foot: String?
    var link: AccountLink?
    let button: String
    let isOn: Bool
    let forms: AccountForms
    let onButton: () -> Void
    let onBack: () -> Void
    @ViewBuilder let rows: Rows

    @State private var keyboardTop: CGFloat?

    private var red: (red: String, rest: String?)? {
        if forms.needsEmailFirst { return (AccountStrings.emailFirst, nil) }
        return forms.problem.map(AccountStrings.problem)
    }

    var body: some View {
        let red = self.red
        ZStack(alignment: .topLeading) {
            HomeBackground()
            FirstStartTitle(title: title, line: line, lines: lines)
                .offset(y: 122)
            VStack(spacing: 0) {
                SettingsGroup { rows }
                if let red {
                    AccountFoot(red: red.red, rest: red.rest)
                } else if let foot {
                    AccountFoot(red: nil, rest: foot)
                }
                if let link {
                    Button(action: link.action) {
                        Text(link.title)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(AppAccent.color)
                            .frame(height: 24)
                            .padding(.horizontal, 20)
                            .contentShape(Rectangle().inset(by: -10))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, red != nil ? 16 : foot != nil ? 27 : 18)
                }
            }
            .frame(width: HomeValues.canvasWidth)
            .offset(y: lines > 1 ? 218 : 204)
            WideButton(title: button, isOn: isOn, isBusy: forms.busy == .form, action: onButton)
                .offset(y: WideButton.top(over: keyboardTop))
            PageBackButton {
                Keyboard.close()
                onBack()
            }
        }
        .firstStartPage()
        .followsKeyboard($keyboardTop)
        .onAppear { forms.pageOpened() }
    }
}

struct AccountLink {
    let title: String
    let action: () -> Void
}

/// 12.5 pt under a group: red, what is wrong; grey, the rest.
struct AccountFoot: View {
    let red: String?
    let rest: String?

    var body: some View {
        let first = Text(red ?? "").foregroundStyle(SettingsValues.Colours.destructive)
        let second = Text(red == nil || rest == nil ? rest ?? "" : " " + (rest ?? "")).foregroundStyle(SettingsValues.Colours.foot)
        Text("\(first)\(second)")
            .font(.system(size: SettingsValues.Foot.size))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, SettingsValues.Foot.side)
            .padding(.top, SettingsValues.Foot.top)
    }
}

/// One row of 52.
struct AccountEmailRow: View {
    @Binding var email: String
    var isFirst = true
    var leadsToNext = false
    let onReturn: () -> Void

    var body: some View {
        AccountField(text: $email, kind: .email, placeholder: AccountStrings.emailField, isFirst: isFirst,
                     leadsToNext: leadsToNext, onReturn: onReturn)
            .padding(.horizontal, 16)
            .frame(height: 52)
    }
}

/// With an eye that shows what is typed.
struct AccountPasswordRow: View {
    @Binding var password: String
    /// iOS may offer to keep it.
    let isRight: @MainActor () -> Bool
    var isFirst = false
    var focus = 0
    let onReturn: () -> Void
    @State private var isHidden = true

    var body: some View {
        HStack(spacing: 0) {
            AccountField(text: $password, kind: .password, placeholder: AccountStrings.passwordField,
                         isHidden: isHidden, isFirst: isFirst, focus: focus, isRight: isRight, onReturn: onReturn)
                .frame(maxHeight: .infinity)
            Button { isHidden.toggle() } label: {
                SymbolIcon(name: isHidden ? AppSymbol.show : AppSymbol.hide, width: 22, weight: .regular)
                    .foregroundStyle(HomeValues.Colours.textMain.opacity(0.55))
                    .frame(width: 54, height: 52)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isHidden ? AccountStrings.showPassword : AccountStrings.hidePassword)
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .frame(height: 52)
    }
}

/// The line between two rows, without making the card higher.
struct AccountRowLine: View {
    var body: some View {
        SettingsDivider()
            .frame(height: 0)
    }
}
