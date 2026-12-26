import Foundation
import Observation

/// Who is signed in, as `Sources/Account/Account.swift` on the iPhone, and when the library is fetched and saved. The laptop never
/// calls `use_here` or `save_parts`: an account that an iPhone from before syncing saves to is only read (LINUX.md, syncing).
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
        /// A new account whose first start isn't done: name, music, artists.
        var isNew: Bool?
    }

    private let host: Host
    private let library: Library
    private let home: Home
    private let file: URL
    private(set) lazy var forms = AccountForms()

    private(set) var person: Person?
    /// Signed out: the music stops and leaves.
    var onLeave: () -> Void = {}
    /// Signing out was pressed: the queue is saved.
    var onAsk: () async -> Void = {}
    /// The person's other devices, for `Engine`.
    var onLine: (Engine.Input) -> Void = { _ in }
    private var needsLibrary = false
    private var isOver = false
    private var isNew = false
    private var progress = 0.0
    private var problem: ServerProblem?
    private var loading: Task<Void, Never>?
    private var looking: Task<Void, Never>?
    private var lastLook = Date.distantPast
    /// Something was changed or announced while the library was being fetched.
    private var looksAgain = false
    private var timer: Task<Void, Never>?
    private var due: Date?
    private var failures = 0
    private var isAsking = false
    /// Hears from the server when another device saved.
    private(set) lazy var line = LiveLine { [weak self] in self?.look(.zero) } tell: { [weak self] in self?.onLine($0) }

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
            isNew = saved.isNew ?? false
        }
        library.onEdit = { [weak self] in self?.save(in: $0) }
        guard person != nil else {
            library.clear()
            home.clear()
            return tell()
        }
        if await !library.shelf.load() { needsLibrary = true }
        await library.arrived()
        tell()
        if needsLibrary { return loadLibrary() }
        home.show()
        look()
    }

    private func save() {
        let data = try? JSONEncoder().encode(File(person: person, needsLibrary: needsLibrary, isOver: isOver, isNew: isNew))
        Private.write(data ?? Data(), to: file)
    }

    /// What stands over the window, and who it is.
    func tell() {
        let cover = !ServerDetails.areHere ? "none" : person == nil ? "welcome" : needsLibrary ? "greeting" : isNew ? "first" : "none"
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
            await library.shelf.settled()
            // The name and photo first: they are on the next page.
            let isEmpty = try await library.shelf.begin()
            await library.arrived()
            // Only an account that can be changed here has something to fill.
            self.isNew = isEmpty && library.canChange
            if self.isNew, session.user.hasGoogle, let name = session.user.givenName {
                library.profile(name: name, photo: nil)
                await library.arrived()
            }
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
                look(.zero)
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

    /// Also only on the iPhone.
    func disconnectGoogle() async throws(ServerProblem) { throw .badPassword }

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
                try await library.shelf.sync { done in
                    Task { @MainActor in
                        self.progress = max(self.progress, 0.1 + done * 0.8)
                        self.tell()
                    }
                }
                await library.arrived()
                progress = 1
                tell()
                _ = await moment
                guard needsLibrary, person != nil else { return }
                needsLibrary = false
                isNew = false
                lastLook = .now
                save()
                home.show()
                tell()
                await line.follow(library.shelf)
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

    /// Fetches what other devices saved, and saves what changed here (LINUX.md 23). Not again within `pause`.
    func look(_ pause: Duration = .seconds(60)) {
        guard person != nil, !needsLibrary, !isOver, Date.now.timeIntervalSince(lastLook) >= pause.milliseconds / 1000 else { return }
        guard looking == nil else {
            if pause == .zero { looksAgain = true }
            return
        }
        timer?.cancel()
        (timer, due) = (nil, nil)
        lastLook = .now
        looking = Task {
            do throws(ServerProblem) {
                repeat {
                    looksAgain = false
                    try await library.shelf.sync()
                } while looksAgain
                failures = 0
                home.makeMixesIfDue()
                await line.follow(library.shelf)
            } catch {
                Log.write("account: didn't look: \(error)")
                if !Task.isCancelled { await failed(error) }
            }
            looking = nil
        }
    }

    private func failed(_ error: ServerProblem) async {
        if error == .signedOut {
            isOver = true
            line.stop()
            return save()
        }
        if await Self.plain(error) == .offline {
            lastLook = .distantPast
            LoadAgain.shared.whenOnline("account") { [self] in look(.zero) }
        } else if error != .tooBig, await library.shelf.hasChanges {
            failures += 1
            save(in: Double(SavedLine.pause(after: failures)))
        }
    }

    /// Something changed here.
    private func save(in delay: TimeInterval) {
        let new = Date.now.addingTimeInterval(delay)
        if let due, due <= new { return }
        due = new
        timer?.cancel()
        timer = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            look(.zero)
        }
    }

    /// Without a network Linux names other reasons than the iPhone does.
    static func plain(_ problem: ServerProblem) async -> ServerProblem {
        guard case .other(status: 0, _) = problem, await !Connectivity.isOnline() else { return problem }
        return .offline
    }

    /// These parts of the library are others now.
    func changed(_ names: Set<String>) {
        guard person != nil, !needsLibrary else { return }
        let kinds = Set(names.compactMap(LibraryKind.of))
        if kinds.contains(.profile) { tell() }
        if !kinds.isDisjoint(with: [.liked, .history, .collections]) { home.show() }
    }

    /// The first start is over for good.
    private func started() {
        guard isNew else { return }
        isNew = false
        save()
        tell()
    }

    // MARK: Signing out

    /// First everything is saved, then the window asks, and says so if something couldn't be saved.
    private func askToSignOut() {
        guard person != nil, !isAsking else { return }
        isAsking = true
        Task { await onAsk() }
        Task {
            await library.shelf.settled()
            if await library.shelf.hasChanges {
                var isDone = false
                Task { try? await library.shelf.sync(); isDone = true }
                // Without a connection it isn't waited for any longer.
                for _ in 0..<50 where !isDone { try? await Task.sleep(for: .milliseconds(100)) }
            }
            isAsking = false
            guard person != nil else { return }
            host.send(["type": "signingOut", "isSaved": await !library.shelf.hasChanges])
        }
    }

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
        isNew = false
        problem = nil
        loading?.cancel()
        looking?.cancel()
        looking = nil
        timer?.cancel()
        (timer, due, failures, looksAgain) = (nil, nil, 0, false)
        line.stop()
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
            askForCode { $0.createAccount() }
        case "forgot":
            forms.email = first
            askForCode { $0.forgotPassword() }
        case "leftCode": forms.codePageClosed()
        case "code": run(after: "password") { await $0.check(first) }
        case "sendAgain": run { await $0.sendAgain(); return .stay }
        case "newPassword":
            forms.password = first
            run { await $0.saveNewPassword() ? .done : .stay }
        case "loadAgain": loadLibrary()
        case "started": started()
        case "askToSignOut": askToSignOut()
        case "signOut": signOut()
        case "look": look()
        default: break
        }
    }

    /// The page for the code opens at once; the mail is asked for meanwhile, and the page goes back if there is none.
    private func askForCode(_ ask: (AccountForms) -> Bool) {
        guard forms.busy == nil else { return }
        let goesOn = ask(forms)
        if goesOn {
            forms.codePageOpened()
            watchCode()
        }
        sendForm(next: goesOn ? "code" : "")
    }

    private func watchCode() {
        withObservationTracking { _ = (forms.codeFailed, forms.codeSent) } onChange: { [self] in
            Task { @MainActor in
                if forms.codeFailed {
                    if let problem = forms.problem { forms.problem = await Self.plain(problem) }
                    sendForm(next: "back")
                    forms.codePageClosed()
                } else {
                    host.send(["type": "form", "isWait": true, "wait": codeWait])
                    watchCode()
                }
            }
        }
    }

    private var codeWait: Int { AccountRules.wait(since: forms.codeSent, for: forms.codeWait, now: .now) }

    private func sendForm(next: String) {
        let text = forms.needsEmailFirst ? (AccountStrings.emailFirst, nil) : forms.problem.map(AccountStrings.problem)
        host.send(["type": "form", "isBusy": false, "problem": text?.0 ?? "", "rest": text?.1 ?? "", "isTaken": forms.problem == .emailTaken,
                   "isWrongCode": forms.problem == .badCode, "next": next, "email": forms.codeEmail, "wait": codeWait])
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
            if next == .done { forms.clear() }
            let step = switch next {
            case .stay: ""
            case .done: "done"
            case .code: page
            }
            sendForm(next: step)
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
