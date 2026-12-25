import Foundation

/// Who is signed in, as `Sources/Account/Account.swift` on the iPhone. Until syncing the laptop only reads: it never calls
/// `use_here` or `save_parts`, so the iPhone stays the one that saves (LINUX.md 2).
@MainActor
final class Account {
    /// Made at the start.
    nonisolated(unsafe) private(set) static var shared: Account!

    struct Person: Codable, Equatable {
        let id: String
        var email: String
        var hasGoogle: Bool
    }

    private struct File: Codable {
        var person: Person?
        /// Signed in, but the library isn't here yet.
        var needsLibrary: Bool?
        /// The server knows this laptop no more: Welcome comes at the next start, the music goes on until then.
        var isOver: Bool?
    }

    private let host: Host
    private let library: Library
    private let home: Home
    private let file: URL
    private(set) lazy var forms = AccountForms()

    private(set) var person: Person?
    /// Signed out: the music stops and leaves.
    var onLeave: () -> Void = {}
    private var needsLibrary = false
    private var isOver = false
    private var progress = 0.0
    private var problem: ServerProblem?
    private var loading: Task<Void, Never>?
    private var looking: Task<Void, Never>?
    private var lastLook = Date.distantPast

    nonisolated init(host: Host, library: Library, home: Home, folder: URL) {
        self.host = host
        self.library = library
        self.home = home
        file = folder.appending(path: "account.json")
        Self.shared = self
    }

    func start() async {
        GooglePage.open = { [host] in host.send(["type": "browse", "url": $0.absoluteString]) }
        if ServerDetails.areHere, let saved = (try? Data(contentsOf: file)).flatMap({ try? JSONDecoder().decode(File.self, from: $0) }) {
            if saved.isOver != true { person = saved.person }
            needsLibrary = saved.needsLibrary ?? false
        }
        guard person != nil else {
            library.clear()
            home.clear()
            return tell()
        }
        await library.load()
        tell()
        if needsLibrary { return loadLibrary() }
        home.show()
        look()
    }

    private func save() {
        let data = try? JSONEncoder().encode(File(person: person, needsLibrary: needsLibrary, isOver: isOver))
        Private.write(data ?? Data(), to: file)
    }

    /// What stands over the window, and who it is.
    func tell() {
        let cover = !ServerDetails.areHere ? "none" : person == nil ? "welcome" : needsLibrary ? "greeting" : "none"
        let text = problem.map(AccountStrings.problem)
        host.send(["type": "account", "isOffered": ServerDetails.areHere, "isIn": person != nil, "cover": cover, "progress": progress,
                   "email": person?.email ?? "", "hasGoogle": person?.hasGoogle ?? false,
                   "name": library.contents.name ?? "", "letter": ProfileRules.initial(library.contents.name) ?? "",
                   "photo": library.contents.photo.map { [$0.absoluteString] } ?? [],
                   "problem": text.map { [$0.red, $0.rest].compactMap { $0 }.joined(separator: " ") } ?? ""])
    }

    // MARK: Signing in

    /// After an email and password, a code or Google's page. Returns when the page may go; its button waits.
    func signIn(_ session: ServerSession, isNew: Bool = false) async throws(ServerProblem) {
        let server = AccountServer.shared
        await server.take(session, isKept: false)
        do throws(ServerProblem) {
            library.clear()
            home.clear()
            var isEmpty = true
            // The name and photo first: they are on the next page.
            if !isNew { isEmpty = try await library.begin() }
            await server.keep()
            Log.write("account: signed in\(isEmpty ? ", nothing on the server" : "")")
            person = Person(id: session.user.id, email: session.user.email ?? "", hasGoogle: session.user.hasGoogle)
            needsLibrary = !isEmpty
            isOver = false
            progress = 0
            problem = nil
            save()
            tell()
            if needsLibrary {
                loadLibrary()
            } else {
                library.tell()
                home.show()
            }
        } catch {
            await server.forget()
            throw error
        }
    }

    func changePassword(_ password: String) async throws(ServerProblem) {
        do throws(ServerProblem) {
            try await AccountServer.shared.send(.newPassword(password))
        } catch {
            if error != .samePassword { throw error }
        }
    }

    /// The address is changed on the iPhone; `AccountForms` asks for this one.
    func changedEmail(_ session: ServerSession) async throws(ServerProblem) { throw .badCode }

    // MARK: The library

    /// "Hi, name": the library comes in. Again when it broke off.
    func loadLibrary() {
        guard needsLibrary, loading == nil else { return }
        problem = nil
        tell()
        loading = Task {
            defer { loading = nil }
            // A small library would be there before the page is.
            async let moment: Void? = try? Task.sleep(for: .seconds(1.4))
            do throws(ServerProblem) {
                try await library.refresh { [self] done in
                    progress = 0.1 + done * 0.8
                    tell()
                }
                progress = 1
                tell()
                _ = await moment
                guard needsLibrary, person != nil else { return }
                needsLibrary = false
                lastLook = .now
                save()
                home.show()
                tell()
            } catch {
                Log.write("account: the library didn't load: \(error)")
                guard person != nil else { return }
                if error == .signedOut { return leave() }
                problem = await Self.plain(error)
                tell()
                if problem == .offline { LoadAgain.shared.whenOnline("account library") { [self] in loadLibrary() } }
            }
        }
    }

    /// Vela was opened, or its window is used again: whether the iPhone changed something (LINUX.md 23).
    func look() {
        guard person != nil, !needsLibrary, !isOver, looking == nil, Date.now.timeIntervalSince(lastLook) > 60 else { return }
        lastLook = .now
        looking = Task {
            defer { looking = nil }
            do throws(ServerProblem) {
                if try await library.refresh() {
                    tell()
                    home.show()
                } else {
                    home.makeMixesIfDue()
                }
            } catch {
                Log.write("account: didn't look: \(error)")
                if error == .signedOut {
                    isOver = true
                    save()
                } else if await Self.plain(error) == .offline {
                    lastLook = .distantPast
                    LoadAgain.shared.whenOnline("account") { [self] in look() }
                }
            }
        }
    }

    /// Without a network Linux names other reasons than the iPhone does.
    static func plain(_ problem: ServerProblem) async -> ServerProblem {
        guard case .other(status: 0, _) = problem, await !Connectivity.isOnline() else { return problem }
        return .offline
    }

    // MARK: Signing out

    /// Only this laptop.
    func signOut() {
        guard person != nil else { return }
        Task { await AccountServer.shared.signOut() }
        leave()
    }

    private func leave() {
        onLeave()
        person = nil
        needsLibrary = false
        problem = nil
        loading?.cancel()
        looking?.cancel()
        forms.clear()
        library.clear()
        home.clear()
        save()
        library.tell()
        tell()
    }
}

/// The pages to type on. The window keeps the words; here they are tried.
extension Account {
    func act(_ action: String, _ first: String, _ second: String) {
        switch action {
        case "google": run { await $0.google(); return Account.shared.person == nil ? .stay : .done }
        case "browser": GooglePage.openAgain()
        case "stopGoogle": GooglePage.stop()
        case "signIn":
            (forms.email, forms.password) = (first, second)
            run { await $0.signIn() }
        case "create":
            (forms.email, forms.password) = (first, second)
            run { await $0.createAccount() }
        case "forgot":
            forms.email = first
            run { await $0.forgotPassword() }
        case "code": run(after: "password") { await $0.check(first) }
        case "sendAgain": run { await $0.sendAgain(); return .stay }
        case "newPassword":
            forms.password = first
            run { await $0.saveNewPassword() ? .done : .stay }
        case "loadAgain": loadLibrary()
        case "signOut": signOut()
        case "look": look()
        default: break
        }
    }

    /// `after`: the page when there is more to do.
    private func run(after page: String = "code", _ work: @escaping @MainActor (AccountForms) async -> AccountForms.Next) {
        // What went wrong before belongs to the page before.
        guard forms.busy == nil else { return }
        forms.clearProblem()
        host.send(["type": "form", "isBusy": true, "problem": "", "rest": "", "isTaken": false, "next": ""])
        Task {
            let next = await work(forms)
            if let problem = forms.problem { forms.problem = await Self.plain(problem) }
            let text = forms.needsEmailFirst ? (AccountStrings.emailFirst, nil) : forms.problem.map(AccountStrings.problem)
            if next == .done { forms.clear() }
            let place = switch next {
            case .stay: ""
            case .done: "done"
            case .code: page
            }
            host.send(["type": "form", "isBusy": false, "problem": text?.0 ?? "", "rest": text?.1 ?? "", "isTaken": forms.problem == .emailTaken,
                       "isWrongCode": forms.problem == .badCode, "next": place, "email": forms.codeEmail,
                       "wait": AccountRules.wait(since: forms.codeSent, for: forms.codeWait, now: .now)])
        }
    }
}

/// Files only this person's account on the laptop can read.
enum Private {
    static func write(_ data: Data, to url: URL) {
        let manager = FileManager.default
        try? data.write(to: url, options: .atomic)
        try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func makeFolder(_ url: URL) {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
}
