import Foundation

/// Signing in and the Account page (0.54.0, `build/mock54`). English only.
enum AccountStrings {
    // MARK: Welcome

    static let nowNeeded = String(localized: "account.nowNeeded", defaultValue: "Vela now needs an account.\nYour library stays and is saved to it.")
    static let google = String(localized: "account.google", defaultValue: "Continue with Google")
    static let email = String(localized: "account.email", defaultValue: "Continue with email")
    static let noConnection = String(localized: "account.noConnection", defaultValue: "No connection.")
    static let noConnectionLine = String(localized: "account.noConnectionLine", defaultValue: "Vela needs one to sign you in.")

    // MARK: Forms

    static let emailField = String(localized: "account.emailField", defaultValue: "Email")
    static let passwordField = String(localized: "account.passwordField", defaultValue: "Password")
    static let showPassword = String(localized: "account.showPassword", defaultValue: "Show password")
    static let hidePassword = String(localized: "account.hidePassword", defaultValue: "Hide password")

    static let createTitle = String(localized: "account.createTitle", defaultValue: "Create your account")
    static let createLine = String(localized: "account.createLine",
                                   defaultValue: "Your library is saved to it and comes back when you sign in on another iPhone.")
    static let create = String(localized: "account.create", defaultValue: "Create account")
    static let atLeast = String(localized: "account.atLeast", defaultValue: "At least 8 characters.")
    static let haveOne = String(localized: "account.haveOne", defaultValue: "I already have an account")
    static let signInInstead = String(localized: "account.signInInstead", defaultValue: "Sign in instead")

    static let backTitle = String(localized: "account.backTitle", defaultValue: "Welcome back")
    static let backLine = String(localized: "account.backLine", defaultValue: "Sign in and your library comes back.")
    static let signIn = String(localized: "account.signIn", defaultValue: "Sign in")
    static let forgot = String(localized: "account.forgot", defaultValue: "Forgot password?")
    static let emailFirst = String(localized: "account.emailFirst", defaultValue: "Type your email first.")

    static let newPasswordTitle = String(localized: "account.newPasswordTitle", defaultValue: "New password")
    static let newPasswordLine = String(localized: "account.newPasswordLine", defaultValue: "Pick a new password and you’re signed in.")
    static let saveAndSignIn = String(localized: "account.saveAndSignIn", defaultValue: "Save and sign in")
    static let changePasswordLine = String(localized: "account.changePasswordLine", defaultValue: "Other iPhones have to sign in again.")
    static let save = String(localized: "account.save", defaultValue: "Save")
    static let passwordForGoogleLine = String(localized: "account.passwordForGoogleLine",
                                              defaultValue: "You’ll sign in with it and your email.")
    static let saveAndDisconnect = String(localized: "account.saveAndDisconnect", defaultValue: "Save and disconnect")

    static let newEmailTitle = String(localized: "account.newEmailTitle", defaultValue: "New email")
    static func newEmailLine(_ email: String) -> String {
        String(format: String(localized: "account.newEmailLine", defaultValue: "Now it’s %@. We’ll send a code to the new one."), email)
    }
    static let next = FirstStartStrings.next

    // MARK: Code

    static let codeTitle = String(localized: "account.codeTitle", defaultValue: "Check your email")
    static func codeLine(_ email: String) -> String {
        String(format: String(localized: "account.codeLine", defaultValue: "We sent a code to %@.\nType it here."), email)
    }
    static let codeField = String(localized: "account.codeField", defaultValue: "Code")
    static let sendAgain = String(localized: "account.sendAgain", defaultValue: "Send it again")
    static func sendAgain(in clock: String) -> String {
        String(format: String(localized: "account.sendAgainIn", defaultValue: "Send it again in %@"), clock)
    }

    // MARK: Hi

    static let hi = String(localized: "account.hi", defaultValue: "Hi")
    static func hi(_ name: String) -> String {
        String(format: String(localized: "account.hiName", defaultValue: "Hi, %@"), name)
    }
    static let loading = String(localized: "account.loading", defaultValue: "Your library is loading")
    static let tryAgain = String(localized: "account.tryAgain", defaultValue: "Try again")

    // MARK: Account

    static let title = String(localized: "account.title", defaultValue: "Account")
    static let nameAndPhoto = String(localized: "account.nameAndPhoto", defaultValue: "Name and photo")
    static let googleRow = String(localized: "account.googleRow", defaultValue: "Google")
    static let connect = String(localized: "account.connect", defaultValue: "Connect")
    static let connected = String(localized: "account.connected", defaultValue: "Connected")
    static let changePassword = String(localized: "account.changePassword", defaultValue: "Change password")
    static let saved = String(localized: "account.saved", defaultValue: "Saved")
    static let useHere = String(localized: "account.useHere", defaultValue: "Use this iPhone instead")
    static let signOut = String(localized: "account.signOut", defaultValue: "Sign out")
    static let delete = String(localized: "account.delete", defaultValue: "Delete account")
    static let cancel = SettingsStrings.cancel

    static let signOutTitle = String(localized: "account.signOutTitle", defaultValue: "Sign out?")
    static let signOutLine = String(localized: "account.signOutLine",
                                    defaultValue: "Your library is saved. It leaves this iPhone and comes back when you sign in again.")
    static let signOutUnsaved = String(localized: "account.signOutUnsaved",
                                       defaultValue: "Your last changes couldn’t be saved. If you sign out now, they’re gone. The rest comes back when you sign in again.")
    static let signOutNothing = String(localized: "account.signOutNothing",
                                       defaultValue: "Your library couldn’t be saved. If you sign out now, what’s only on this iPhone is gone.")
    static let deleteTitle = String(localized: "account.deleteTitle", defaultValue: "Delete your account?")
    static let deleteLine = String(localized: "account.deleteLine",
                                   defaultValue: "Your account and your whole library are gone for good, also on this iPhone.")
    static let deleteNow = String(localized: "account.deleteNow", defaultValue: "Delete")
    static let disconnectTitle = String(localized: "account.disconnectTitle", defaultValue: "Disconnect Google?")
    static let disconnectLine = String(localized: "account.disconnectLine",
                                       defaultValue: "You then sign in with your email and password. Your library stays.")
    static let disconnectNoPassword = String(localized: "account.disconnectNoPassword",
                                             defaultValue: "You pick a password first. You then sign in with your email and that password. Your library stays.")
    static let disconnect = String(localized: "account.disconnect", defaultValue: "Disconnect")
    static let notDeletedOffline = String(localized: "account.notDeletedOffline", defaultValue: "No connection. Your account wasn’t deleted.")
    static let notDeleted = String(localized: "account.notDeleted", defaultValue: "That didn’t work. Your account wasn’t deleted.")

    /// "Today, 9:38"
    static func saved(_ line: SavedLine) -> String {
        switch line {
        case .saving: String(localized: "account.savedSaving", defaultValue: "Saving…")
        case .waiting: String(localized: "account.savedWaiting", defaultValue: "Waiting for a connection")
        case .elsewhere: String(localized: "account.savedElsewhere", defaultValue: "From another iPhone")
        case .tooBig: String(localized: "account.savedTooBig", defaultValue: "Full, over 40 MB")
        case .failed: String(localized: "account.savedFailed", defaultValue: "Not yet, tries again")
        case let .at(date): moment(date)
        }
    }

    private static func moment(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        let day = if Calendar.current.isDateInToday(date) {
            String(localized: "account.today", defaultValue: "Today")
        } else if Calendar.current.isDateInYesterday(date) {
            String(localized: "account.yesterday", defaultValue: "Yesterday")
        } else {
            date.formatted(.dateTime.day().month(.abbreviated))
        }
        return day + ", " + time
    }

    // MARK: Problems

    /// In red, and what to do about it.
    static func problem(_ problem: ServerProblem) -> (red: String, rest: String?) {
        switch problem {
        case .offline:
            (noConnection, String(localized: "account.problem.offline", defaultValue: "Try again when there is one."))
        case .wrongPassword:
            (String(localized: "account.problem.wrong", defaultValue: "That email and password don’t match."),
             String(localized: "account.problem.wrongRest", defaultValue: "Check both, or set a new password."))
        case .emailTaken:
            (String(localized: "account.problem.taken", defaultValue: "There is already an account with this email."), nil)
        case .badEmail:
            (String(localized: "account.problem.email", defaultValue: "No code can be sent to this email."),
             String(localized: "account.problem.emailRest", defaultValue: "Check how it’s spelled."))
        case .badPassword:
            (String(localized: "account.problem.weak", defaultValue: "This password is too easy to guess."), nil)
        case .badCode:
            (String(localized: "account.problem.code", defaultValue: "That code is wrong or too old."), nil)
        case let .codeJustSent(seconds):
            (String(format: String(localized: "account.problem.justSent", defaultValue: "A code was sent just now. Try again in %@."),
                    AccountRules.clock(seconds)), nil)
        case .tooManyCodes:
            (String(localized: "account.problem.codes", defaultValue: "Too many codes were sent."),
             String(localized: "account.problem.codesRest", defaultValue: "Try again in an hour."))
        case .tooManyTries:
            (String(localized: "account.problem.tries", defaultValue: "Too many tries."),
             String(localized: "account.problem.triesRest", defaultValue: "Wait a few minutes."))
        case .signUpClosed:
            (String(localized: "account.problem.closed", defaultValue: "Vela takes no new accounts right now."), nil)
        case .googleTaken:
            (String(localized: "account.problem.google", defaultValue: "This Google account has a Vela account of its own."), nil)
        case .signedOut:
            (String(localized: "account.problem.signedOut", defaultValue: "You’re signed out."),
             String(localized: "account.problem.signedOutRest", defaultValue: "Open Vela again to sign in."))
        case .notConfirmed, .samePassword, .googleConnected, .keyExpired, .otherDevice, .tooBig, .other:
            (String(localized: "account.problem.other", defaultValue: "That didn’t work."),
             String(localized: "account.problem.otherRest", defaultValue: "Try again in a moment."))
        }
    }
}
