import SwiftUI

/// Settings > the name: everything about the account (0.54.0, `build/mock54`).
struct AccountScreen: View {
    let services: PageServices
    let forms: AccountForms
    let onBack: () -> Void

    private enum Work {
        case google, useHere, signOut, delete
    }

    private enum Question: Hashable {
        case signOut, delete, disconnect(hasPassword: Bool)
    }

    @State private var work: Work?
    @State private var question: Question?
    @State private var googleProblem: ServerProblem?
    @State private var deleteFailed: String?

    private typealias S = SettingsValues
    private typealias C = SettingsValues.Colours

    private var account: Account { .shared }
    private var keeper: LibraryKeeper { AppModel.shared.keeper }

    var body: some View {
        let person = account.person
        SettingsPage(title: AccountStrings.title, onBack: onBack) {
            SettingsGroup {
                row(AccountStrings.nameAndPhoto, value: Profile.shared.name ?? "") { services.sheets.openProfile() }
                SettingsDivider()
                row(AccountStrings.emailField, value: person?.email ?? "") {
                    forms.newEmail = ""
                    services.open(.newEmail)
                }
                SettingsDivider()
                row(AccountStrings.googleRow, value: person?.hasGoogle == true ? AccountStrings.connected : AccountStrings.connect,
                    kind: .google, action: tapGoogle)
                if person?.hasPassword == true {
                    SettingsDivider()
                    row(AccountStrings.changePassword, value: "") {
                        forms.password = ""
                        services.open(.changePassword)
                    }
                }
                SettingsDivider()
                AccountRow(title: AccountStrings.saved, value: AccountStrings.saved(keeper.line))
                    .accessibilityElement(children: .combine)
                if keeper.line == .elsewhere {
                    SettingsDivider()
                    button(AccountStrings.useHere, colour: AppAccent.color, kind: .useHere) {
                        run(.useHere) { await keeper.useHere() }
                    }
                }
            }
            if let problem = googleProblem.map(AccountStrings.problem) {
                AccountFoot(red: problem.red, rest: problem.rest)
            }

            SettingsGroup {
                button(AccountStrings.signOut, colour: C.text, kind: .signOut) {
                    deleteFailed = nil
                    // First everything is saved, then it asks.
                    run(.signOut) {
                        await keeper.save()
                        question = .signOut
                    }
                }
                SettingsDivider()
                button(AccountStrings.delete, colour: C.destructive, kind: .delete) {
                    deleteFailed = nil
                    question = .delete
                }
            }
            .padding(.top, S.Group.gapAbove)
            if let deleteFailed { AccountFoot(red: deleteFailed, rest: nil) }
        }
        .animation(.smooth(duration: 0.3), value: keeper.line == .elsewhere)
        .task { await account.refresh() }
        .alert(title, isPresented: isAsking, presenting: question) { question in
            switch question {
            case .signOut:
                Button(AccountStrings.signOut, role: .destructive) { run(.signOut) { await account.signOut() } }
            case .delete:
                Button(AccountStrings.deleteNow, role: .destructive) { run(.delete) { await delete() } }
            case .disconnect(hasPassword: false):
                Button(AccountStrings.disconnect, role: .destructive) {
                    forms.password = ""
                    services.open(.passwordForGoogle)
                }
            case .disconnect(hasPassword: true):
                Button(AccountStrings.disconnect, role: .destructive) { run(.google) { await google { () async throws(ServerProblem) in try await account.disconnectGoogle() } } }
            }
            Button(AccountStrings.cancel, role: .cancel) {}
        } message: { question in
            Text(line(question))
        }
    }

    // MARK: Questions

    private var isAsking: Binding<Bool> {
        Binding(get: { question != nil }, set: { if !$0 { question = nil } })
    }

    private var title: String {
        switch question {
        case .signOut: AccountStrings.signOutTitle
        case .delete: AccountStrings.deleteTitle
        case .disconnect: AccountStrings.disconnectTitle
        case nil: ""
        }
    }

    private func line(_ question: Question) -> String {
        switch question {
        case .signOut:
            keeper.isDone ? AccountStrings.signOutLine
                : keeper.savedAt == nil ? AccountStrings.signOutNothing : AccountStrings.signOutUnsaved
        case .delete: AccountStrings.deleteLine
        case let .disconnect(hasPassword): hasPassword ? AccountStrings.disconnectLine : AccountStrings.disconnectNoPassword
        }
    }

    // MARK: Work

    private func run(_ kind: Work, _ action: @escaping @MainActor () async -> Void) {
        guard work == nil else { return }
        work = kind
        Task {
            await action()
            work = nil
        }
    }

    private func tapGoogle() {
        if account.person?.hasGoogle == true {
            run(.google) {
                await google { () async throws(ServerProblem) in question = .disconnect(hasPassword: try await account.opensWithPassword()) }
            }
        } else {
            run(.google) { await google { () async throws(ServerProblem) in _ = try await account.connectGoogle() } }
        }
    }

    private func google(_ action: @MainActor () async throws(ServerProblem) -> Void) async {
        googleProblem = nil
        do throws(ServerProblem) {
            try await action()
        } catch {
            // The same account was chosen again.
            if error != .googleConnected { googleProblem = error }
        }
    }

    private func delete() async {
        do throws(ServerProblem) {
            try await account.delete()
        } catch {
            if error == .signedOut { account.sessionEnded() }
            deleteFailed = error == .offline ? AccountStrings.notDeletedOffline : AccountStrings.notDeleted
        }
    }

    // MARK: Rows

    private func row(_ title: String, value: String, kind: Work? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            AccountRow(title: title, value: value, isBusy: kind != nil && work == kind, opens: true)
        }
        .buttonStyle(.plain)
        .disabled(work != nil)
    }

    private func button(_ title: String, colour: Color, kind: Work, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            AccountRow(title: title, value: "", colour: colour, isBusy: work == kind)
        }
        .buttonStyle(.plain)
        .disabled(work != nil)
    }
}

/// Title, a grey value on the right, and a chevron when it opens something.
private struct AccountRow: View {
    let title: String
    let value: String
    var colour = SettingsValues.Colours.text
    var isBusy = false
    var opens = false

    private typealias G = SettingsValues.Group

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: G.titleSize))
                .foregroundStyle(colour)
                .layoutPriority(1)
            Spacer(minLength: 0)
            if isBusy {
                ProgressView()
                    .controlSize(.small)
            } else {
                Text(value)
                    .font(.system(size: G.titleSize))
                    .foregroundStyle(SettingsValues.Colours.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if opens { SettingsChevron(colour: SettingsValues.Colours.faint) }
        }
        .padding(.horizontal, G.padding)
        .frame(height: G.cellHeight)
        .contentShape(.rect)
    }
}
