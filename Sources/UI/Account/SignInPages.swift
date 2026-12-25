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
        Task { if await forms.createAccount() == .code { onCode() } }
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
            case .done: Keyboard.close()
            case .stay: break
            }
        }
    }

    private func forgot() {
        Task { if await forms.forgotPassword() == .code { onCode() } }
    }
}

/// "New password": after a code, and from the Account page (0.54.0).
struct NewPasswordPage: View {
    @Bindable var forms: AccountForms
    /// Signed in already.
    let isChange: Bool
    let onDone: () -> Void
    let onBack: () -> Void

    var body: some View {
        AccountFormPage(title: AccountStrings.newPasswordTitle,
                        line: isChange ? AccountStrings.changePasswordLine : AccountStrings.newPasswordLine,
                        foot: AccountStrings.atLeast,
                        button: isChange ? AccountStrings.save : AccountStrings.saveAndSignIn,
                        isOn: AccountRules.isPassword(forms.password), forms: forms, onButton: save, onBack: onBack) {
            AccountPasswordRow(password: $forms.password, isRight: { forms.isPasswordRight }, isFirst: true, onReturn: save)
        }
        .onChange(of: forms.password) { forms.clearProblem() }
    }

    private func save() {
        Task {
            guard await isChange ? forms.changePassword() : forms.saveNewPassword() else { return }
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
        Task { if await forms.changeEmail() { onCode() } }
    }
}
