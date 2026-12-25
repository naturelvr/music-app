import SwiftUI

/// "Create your account" (0.54.0).
struct CreateAccountPage: View {
    @Bindable var forms: AccountForms
    let onCode: () -> Void
    let onSignIn: () -> Void
    let onBack: () -> Void
    @State private var passwordFocus = 0

    private var isTaken: Bool { forms.problem == .emailTaken }

    var body: some View {
        AccountFormPage(title: AccountStrings.createTitle, line: AccountStrings.createLine, lines: 2, foot: AccountStrings.atLeast,
                        link: AccountLink(title: isTaken ? AccountStrings.signInInstead : AccountStrings.haveOne, action: onSignIn),
                        button: AccountStrings.create, isOn: forms.canSubmit && !isTaken, forms: forms,
                        onButton: create, onBack: onBack) {
            AccountEmailRow(email: $forms.email, leadsToNext: true) { passwordFocus += 1 }
            AccountRowLine()
            AccountPasswordRow(password: $forms.password, isRight: { forms.isPasswordRight }, focus: passwordFocus, onReturn: create)
        }
        .onChange(of: forms.email) { forms.clearProblem() }
        .onChange(of: forms.password) { if !isTaken { forms.clearProblem() } }
    }

    private func create() {
        guard !isTaken else { return }
        if forms.createAccount() { onCode() }
    }
}

/// "Welcome back" (0.54.0).
struct SignInPage: View {
    @Bindable var forms: AccountForms
    let onCode: () -> Void
    let onBack: () -> Void
    @State private var passwordFocus = 0

    var body: some View {
        AccountFormPage(title: AccountStrings.backTitle, line: AccountStrings.backLine,
                        link: AccountLink(title: AccountStrings.forgot, action: forgot),
                        button: AccountStrings.signIn, isOn: forms.canSignIn, forms: forms,
                        onButton: signIn, onBack: onBack) {
            // The address may have come along from "Create your account".
            AccountEmailRow(email: $forms.email, isFirst: AccountRules.email(forms.email) == nil, leadsToNext: true) { passwordFocus += 1 }
            AccountRowLine()
            AccountPasswordRow(password: $forms.password, isRight: { forms.isPasswordRight }, isFirst: AccountRules.email(forms.email) != nil,
                               focus: passwordFocus, onReturn: signIn)
        }
        .onChange(of: forms.email) { forms.clearProblem() }
        .onChange(of: forms.password) { forms.clearProblem() }
    }

    private func signIn() {
        Task {
            switch await forms.signIn() {
            case .code: onCode()
            case .done, .stay: break
            }
        }
    }

    private func forgot() {
        if forms.forgotPassword() { onCode() }
    }
}

/// "New password": after a code, and from the Account page (0.54.0).
struct NewPasswordPage: View {
    enum Use {
        /// "Forgot password?"
        case recovery
        case change
        /// An account made with Google gets one before Google goes (0.55.0).
        case disconnectGoogle
    }

    @Bindable var forms: AccountForms
    let use: Use
    let onDone: () -> Void
    let onBack: () -> Void

    var body: some View {
        AccountFormPage(title: AccountStrings.newPasswordTitle,
                        line: line,
                        foot: AccountStrings.atLeast,
                        button: button,
                        isOn: AccountRules.isPassword(forms.password), forms: forms, onButton: save, onBack: onBack) {
            AccountPasswordRow(password: $forms.password, isRight: { forms.isPasswordRight }, isFirst: true, onReturn: save)
        }
        .onChange(of: forms.password) { forms.clearProblem() }
    }

    private var line: String {
        switch use {
        case .recovery: AccountStrings.newPasswordLine
        case .change: AccountStrings.changePasswordLine
        case .disconnectGoogle: AccountStrings.passwordForGoogleLine
        }
    }

    private var button: String {
        switch use {
        case .recovery: AccountStrings.saveAndSignIn
        case .change: AccountStrings.save
        case .disconnectGoogle: AccountStrings.saveAndDisconnect
        }
    }

    private func save() {
        Task {
            let isSaved = switch use {
            case .recovery: await forms.saveNewPassword()
            case .change: await forms.changePassword()
            case .disconnectGoogle: await forms.disconnectGoogle()
            }
            guard isSaved else { return }
            Keyboard.close()
            onDone()
        }
    }
}

/// "New email" (0.54.0).
struct NewEmailPage: View {
    @Bindable var forms: AccountForms
    let onCode: () -> Void
    let onBack: () -> Void

    var body: some View {
        AccountFormPage(title: AccountStrings.newEmailTitle,
                        line: AccountStrings.newEmailLine(Account.shared.person?.email ?? ""), lines: 2,
                        button: AccountStrings.next, isOn: forms.canChangeEmail, forms: forms, onButton: go, onBack: onBack) {
            AccountEmailRow(email: $forms.newEmail, onReturn: go)
        }
        .onChange(of: forms.newEmail) { forms.clearProblem() }
    }

    private func go() {
        if forms.changeEmail() { onCode() }
    }
}
