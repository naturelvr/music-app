import Foundation
import Observation

/// What is typed on the account pages, and what happens with it (0.54.0). One for all pages, so that a password
/// never stands in a page's address.
@MainActor
@Observable
final class AccountForms {
    /// What a code is for.
    enum Purpose {
        case signUp, forgotPassword, newEmail
    }

    /// Which page follows.
    enum Next {
        case stay, code, done
    }

    enum Busy {
        case google, form, code
    }

    var email = ""
    var password = ""
    var newEmail = ""
    private(set) var busy: Busy?
    /// Said on the page in front; gone with the next letter typed.
    var problem: ServerProblem?
    /// "Forgot password?" without an address.
    var needsEmailFirst = false
    private(set) var purpose = Purpose.signUp
    /// When the last code was sent, and how long until the next one.
    private(set) var codeSent = Date()
    private(set) var codeWait = AccountRules.codeWait

    /// This address signed up before without typing its code, maybe with another password.
    @ObservationIgnored private var setsPassword = false
    @ObservationIgnored private var askedEmail: String?
    /// After "Forgot password?": counts once the new password is there.
    @ObservationIgnored private var recovered: ServerSession?
    /// The server took the password: only then may iOS offer to keep it.
    @ObservationIgnored private(set) var isPasswordRight = false

    /// The mail with the code is asked for while its page opens already (0.55.0): the server answers only once the
    /// mail is sent, a second later.
    @ObservationIgnored private var asking: Task<Void, Never>?
    /// There is no code: back to the page before, which says why. Until `problem` is gone.
    private(set) var codeFailed = false
    @ObservationIgnored private var isGoingBack = false
    @ObservationIgnored private var isCodeShown = false

    private var server: AccountServer { .shared }

    var codeEmail: String { purpose == .newEmail ? AccountRules.email(newEmail) ?? newEmail : AccountRules.email(email) ?? email }
    var canSubmit: Bool { AccountRules.email(email) != nil && AccountRules.isPassword(password) }
    /// An older password may be of any length.
    var canSignIn: Bool { AccountRules.email(email) != nil && !password.isEmpty }
    var canChangeEmail: Bool {
        AccountRules.email(newEmail).map { $0 != Account.shared.person?.email.lowercased() } ?? false
    }

    func pageOpened() {
        // Back from the code page: why stays.
        if isGoingBack { isGoingBack = false } else { clearProblem() }
        isPasswordRight = false
    }

    func codePageOpened() {
        isCodeShown = true
        clearProblem()
    }

    func codePageClosed() { isCodeShown = false }

    func clearProblem() {
        problem = nil
        needsEmailFirst = false
        codeFailed = false
    }

    /// Signed in or out.
    func clear() {
        asking?.cancel()
        asking = nil
        isGoingBack = false
        clearProblem()
        email = ""
        password = ""
        newEmail = ""
        recovered = nil
        askedEmail = nil
        setsPassword = false
    }

    /// `.stay`: it didn't work, and `problem` says why.
    private func run(_ kind: Busy, _ work: @MainActor () async throws(ServerProblem) -> Next) async -> Next {
        guard busy == nil else { return .stay }
        busy = kind
        isPasswordRight = false
        clearProblem()
        defer { busy = nil }
        do throws(ServerProblem) {
            return try await work()
        } catch {
            AppModel.shared.metrics.recordQueueEvent("Account: \(kind) failed: \(error)")
            problem = error
            return .stay
        }
    }

    // MARK: Signing in

    func google() async {
        _ = await run(.google) { () async throws(ServerProblem) in
            guard let proof = try await GooglePage.ask() else { return .stay }
            let session = try await server.send(.google(idToken: proof.idToken, accessToken: proof.accessToken, nonce: proof.nonce,
                                                        connecting: false), for: ServerSession.self)
            try await Account.shared.signIn(session)
            return .done
        }
    }

    /// True: on to the code page.
    func createAccount() -> Bool {
        guard canSubmit, let email = AccountRules.email(email) else { return false }
        let password = password
        return askForCode(.signUp) { [self] () async throws(ServerProblem) in
            do throws(ServerProblem) {
                let person = try await server.send(.signUp(email: email, password: password), for: ServerPerson.self)
                if person.isTaken { throw .emailTaken }
                setsPassword = !person.isNew
                sent(.signUp)
            } catch {
                guard case let .codeJustSent(seconds) = error else { throw error }
                // Back from the code page and on again.
                setsPassword = true
                sent(.signUp, wait: seconds)
            }
        }
    }

    func signIn() async -> Next {
        guard canSignIn, let email = AccountRules.email(email) else { return .stay }
        return await run(.form) { () async throws(ServerProblem) in
            do throws(ServerProblem) {
                let session = try await server.send(.signIn(email: email, password: password), for: ServerSession.self)
                try await Account.shared.signIn(session)
                isPasswordRight = true
                return .done
            } catch {
                guard error == .notConfirmed else { throw error }
                // The code was never typed.
                setsPassword = false
                try await send(.signUp, to: email)
                return .code
            }
        }
    }

    /// True: on to the code page.
    func forgotPassword() -> Bool {
        guard let email = AccountRules.email(email) else {
            clearProblem()
            needsEmailFirst = true
            return false
        }
        return askForCode(.forgotPassword) { [self] () async throws(ServerProblem) in try await send(.forgotPassword, to: email) }
    }

    // MARK: Codes

    private func askForCode(_ purpose: Purpose, _ ask: @escaping @MainActor () async throws(ServerProblem) -> Void) -> Bool {
        guard busy == nil else { return false }
        clearProblem()
        isPasswordRight = false
        asking?.cancel()
        self.purpose = purpose
        // Counts from the full minute once the mail is sent.
        codeSent = Date().addingTimeInterval(20)
        codeWait = AccountRules.codeWait
        let started = Date()
        asking = Task {
            do throws(ServerProblem) {
                try await ask()
            } catch {
                guard !Task.isCancelled else { return }
                AppModel.shared.metrics.recordQueueEvent("Account: no code: \(error)")
                // Not while the page still comes in.
                try? await Task.sleep(for: .seconds(max(0.8 - Date().timeIntervalSince(started), 0)))
                guard !Task.isCancelled else { return }
                problem = error
                codeFailed = isCodeShown
                isGoingBack = isCodeShown
            }
            if !Task.isCancelled { asking = nil }
        }
        return true
    }

    private func sent(_ purpose: Purpose, wait: Int = AccountRules.codeWait) {
        self.purpose = purpose
        codeSent = Date()
        codeWait = wait
    }

    private func send(_ purpose: Purpose, to email: String) async throws(ServerProblem) {
        do throws(ServerProblem) {
            try await server.send(.sendAgain(purpose.code, email: email))
            sent(purpose)
        } catch {
            guard case let .codeJustSent(seconds) = error else { throw error }
            sent(purpose, wait: seconds)
        }
    }

    func sendAgain() async {
        _ = await run(.code) { () async throws(ServerProblem) in
            if purpose == .newEmail { try await askForNewEmail(codeEmail) } else { try await send(purpose, to: codeEmail) }
            return .done
        }
    }

    /// `.done`: signed in, or the address is changed. `.code`: the code was right and the new password is next.
    func check(_ code: String) async -> Next {
        await asking?.value
        guard !codeFailed else { return .stay }
        return await run(.code) { () async throws(ServerProblem) in
            let session = try await server.send(.check(code, for: purpose.code, email: codeEmail), for: ServerSession.self)
            switch purpose {
            case .signUp:
                if setsPassword {
                    await server.take(session, isKept: false)
                    try await Account.shared.changePassword(password)
                }
                try await Account.shared.signIn(session, isNew: true)
            case .forgotPassword:
                recovered = session
                password = ""
                return .code
            case .newEmail:
                try await Account.shared.changedEmail(session)
            }
            return .done
        }
    }

    /// After "Forgot password?".
    func saveNewPassword() async -> Bool {
        guard let recovered, AccountRules.isPassword(password) else { return false }
        return await run(.form) { () async throws(ServerProblem) in
            await server.take(recovered, isKept: false)
            try await Account.shared.changePassword(password)
            try await Account.shared.signIn(recovered)
            isPasswordRight = true
            return .done
        } == .done
    }

    // MARK: The account

    func changePassword() async -> Bool {
        guard AccountRules.isPassword(password) else { return false }
        return await run(.form) { () async throws(ServerProblem) in
            try await Account.shared.changePassword(password)
            isPasswordRight = true
            return .done
        } == .done
    }

    /// After its password was set here: this account had none (0.55.0).
    func disconnectGoogle() async -> Bool {
        guard AccountRules.isPassword(password) else { return false }
        return await run(.form) { () async throws(ServerProblem) in
            try await Account.shared.changePassword(password)
            try await Account.shared.disconnectGoogle()
            isPasswordRight = true
            return .done
        } == .done
    }

    /// True: on to the code page.
    func changeEmail() -> Bool {
        guard canChangeEmail, let email = AccountRules.email(newEmail) else { return false }
        return askForCode(.newEmail) { [self] () async throws(ServerProblem) in try await askForNewEmail(email) }
    }

    private func askForNewEmail(_ email: String) async throws(ServerProblem) {
        do throws(ServerProblem) {
            try await server.send(.newEmail(email))
            askedEmail = email
            sent(.newEmail)
        } catch {
            // The code that was just sent may have gone to another address.
            guard case let .codeJustSent(seconds) = error, askedEmail == email else { throw error }
            sent(.newEmail, wait: seconds)
        }
    }
}

private extension AccountForms.Purpose {
    var code: ServerCall.Code {
        switch self {
        case .signUp: .signup
        case .forgotPassword: .recovery
        case .newEmail: .newEmail
        }
    }
}
