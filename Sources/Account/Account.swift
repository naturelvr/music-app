import Foundation
import Observation
import SwiftUI
import UIKit

/// Who is signed in (0.54.0). Vela opens and plays without asking the server; it is asked when something is
/// saved or changed. `account.json` says who, the Keychain holds the keys.
@MainActor
@Observable
final class Account {
    static let shared = Account()

    struct Person: Codable, Equatable {
        let id: String
        var email: String
        var hasGoogle: Bool
        /// An account made with Google has none.
        var hasPassword: Bool
        var googleIDs: [String]

        init(_ person: ServerPerson) {
            id = person.id
            email = person.email ?? ""
            hasGoogle = person.hasGoogle
            hasPassword = person.hasPassword
            googleIDs = person.googleIDs
        }
    }

    private struct File: Codable {
        var person: Person?
        /// This iPhone, until the next sign-in. One saves at a time.
        var device: UUID?
        /// Signed in, but the library isn't here yet.
        var needsLibrary: Bool?
        /// Signed out, but the library may still be here.
        var mustClear: Bool?
        /// Somebody was signed in here before.
        var wasUsed: Bool?
        /// The person whose photo was compared with Google's (0.56.0).
        var photoChecked: String?
    }

    /// What stands over the app.
    enum Cover {
        case none, welcome
        /// "Hi, name", while the library loads.
        case greeting
        /// A new account: name and music.
        case newcomer
    }

    private(set) var person: Person?
    private(set) var needsLibrary = false
    /// 0...1 of the library.
    private(set) var progress = 0.0
    /// Why it isn't here yet.
    private(set) var greetingProblem: ServerProblem?
    /// False: Vela had music before there were accounts, and Welcome says so.
    private(set) var wasUsed = false

    @ObservationIgnored private(set) var device = UUID()
    /// The server knows this iPhone no more: Welcome comes when Vela is opened the next time.
    @ObservationIgnored private var isSessionOver = false
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private let file = SafeFile<File>(folder: .applicationSupportDirectory, name: "account")

    private var app: AppModel { .shared }

    private init() {
        load()
    }

    var loadNote: String { file.note }

    var cover: Cover {
        if LyricsLab.isOn { return .none }
        // The iPhone wasn't unlocked yet: nobody sees this.
        if file.isWaiting { return .none }
        if person == nil { return .welcome }
        if needsLibrary { return .greeting }
        return Profile.shared.isFirstStart ? .newcomer : .none
    }

    // MARK: File

    private func load() {
        guard let saved = file.load() else { return }
        person = saved.person
        device = saved.device ?? device
        needsLibrary = saved.needsLibrary ?? false
        wasUsed = saved.wasUsed ?? false
        mustClear = saved.mustClear ?? false
        photoChecked = saved.photoChecked
    }

    @ObservationIgnored private var mustClear = false
    @ObservationIgnored private var photoChecked: String?
    @ObservationIgnored private var checkingPhoto: Task<Void, Never>?
    @ObservationIgnored private var clearing: Task<Void, Never>?

    private func save() {
        file.save(File(person: person, device: device, needsLibrary: needsLibrary, mustClear: mustClear, wasUsed: wasUsed,
                       photoChecked: photoChecked))
    }

    /// Vela was opened, or came to the front.
    func appBecameActive() {
        if file.isWaiting { load() }
        guard !file.isWaiting else { return }
        if mustClear {
            // Closed while signing out.
            clear()
        } else if isSessionOver {
            isSessionOver = false
            note("the server knows this iPhone no more: Welcome")
            withAnimation(Self.fade) { person = nil }
            save()
        } else if needsLibrary {
            loadLibrary()
        } else {
            removeGooglePhoto()
        }
    }

    static let fade = Animation.easeOut(duration: 0.35)

    private func note(_ line: String) {
        app.metrics.recordQueueEvent("Account: " + line)
    }

    // MARK: Signing in

    /// After an email and password, a code or Google's page. Returns when the page may go; its button waits.
    /// `isNew`: the account was made just now.
    func signIn(_ session: ServerSession, isNew: Bool = false) async throws(ServerProblem) {
        await clearing?.value
        let server = AccountServer.shared
        await server.take(session, isKept: false)
        device = UUID()
        do throws(ServerProblem) {
            // From now on the other iPhone saves no more, so that nothing changes while the library is read.
            try await server.send(.useHere(device: device))
            var names: [String] = []
            if !isNew { names = try await app.keeper.names() }
            if names.isEmpty {
                takeName(from: session.user)
            } else if Profile.shared.isFirstStart {
                // The name and photo first: they are on the next page.
                app.keeper.restoreProfile(try await app.keeper.fetch(names.filter { LibraryKind.of($0) == .profile }))
            }
            await server.keep()
            note("signed in, \(names.count) parts on the server\(isNew ? ", new" : "")")
            app.keeper.begin()
            progress = 0
            greetingProblem = nil
            isSessionOver = false
            wasUsed = true
            withAnimation(Self.fade) {
                person = Person(session.user)
                needsLibrary = !names.isEmpty
            }
            save()
            if needsLibrary { loadLibrary() } else { app.keeper.saveSoon() }
        } catch {
            await server.forget()
            throw error
        }
    }

    /// A new account made with Google: the name page is skipped. Google's picture isn't taken (Nikola, 25 Dec):
    /// without an own photo there is the grey letter.
    private func takeName(from user: ServerPerson) {
        guard user.hasGoogle, Profile.shared.name == nil else { return }
        Profile.shared.update(name: user.givenName ?? "", photo: .keep)
    }

    /// 0.54.0 and 0.55.0 took Google's picture, often a letter on a colour. It goes, once for each person; a photo
    /// chosen in Vela stays. Without a connection it is tried again the next time Vela is opened.
    private func removeGooglePhoto() {
        guard let id = person?.id, photoChecked != id, checkingPhoto == nil, Profile.shared.isLoaded else { return }
        guard let photo = Profile.shared.photoURL else { return donePhoto(id) }
        checkingPhoto = Task {
            defer { checkingPhoto = nil }
            guard let user = try? await AccountServer.shared.send(.person, for: ServerPerson.self), user.id == id else { return }
            guard let url = user.photoURL else { return donePhoto(id) }
            var request = URLRequest(url: url)
            request.timeoutInterval = 10
            guard let (data, status) = try? await AccountServer.load(request) else { return }
            let isGoogles = await Task.detached(priority: .utility) {
                guard status == 200, let own = UIImage(contentsOfFile: photo.path), let googles = UIImage(data: data) else { return false }
                return SamePicture.isSame(Self.colours(own), Self.colours(googles))
            }.value
            // Signed out, or another photo in the meantime.
            guard person?.id == id, Profile.shared.photoURL == photo else { return }
            if isGoogles {
                Profile.shared.update(name: Profile.shared.name ?? "", photo: .remove)
                note("Google's picture removed")
            }
            donePhoto(id)
        }
    }

    private func donePhoto(_ id: String) {
        photoChecked = id
        save()
    }

    /// The picture very small: red, green and blue of each point.
    nonisolated private static func colours(_ image: UIImage) -> [UInt8] {
        let side = SamePicture.side
        guard let picture = image.cgImage,
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return [] }
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return [] }
        return (0..<side * side * 4).filter { $0 % 4 != 3 }.map { bytes[$0] }
    }

    /// "Hi, name": the library comes in. Again when it broke off.
    func loadLibrary() {
        guard needsLibrary, loading == nil else { return }
        greetingProblem = nil
        loading = Task {
            defer { loading = nil }
            // A small library would be there before the page is.
            async let moment: Void? = try? Task.sleep(for: .seconds(1.4))
            do throws(ServerProblem) {
                let names = try await app.keeper.names()
                withAnimation(.easeOut(duration: 0.3)) { progress = 0.2 }
                let parts = try await app.keeper.fetch(names) { [self] done in
                    withAnimation(.easeOut(duration: 0.3)) { progress = 0.2 + done * 0.7 }
                }
                guard needsLibrary else { return }
                await app.keeper.restore(parts)
                withAnimation(.easeOut(duration: 0.4)) { progress = 1 }
                _ = await moment
                note("library is here, \(parts.count) parts")
                needsLibrary = false
                save()
                withAnimation(Self.fade) { Profile.shared.finishFirstStart() }
                app.keeper.saveSoon()
                app.mixes.refreshIfDue()
                removeGooglePhoto()
            } catch {
                note("library didn't load: \(error)")
                if error == .signedOut {
                    withAnimation(Self.fade) {
                        person = nil
                        needsLibrary = false
                    }
                    await AccountServer.shared.forget()
                    save()
                    return
                }
                withAnimation { greetingProblem = error }
                if error == .offline {
                    LoadAgain.shared.whenOnline("account library") { [self] in loadLibrary() }
                }
            }
        }
    }

    // MARK: The account

    /// The Account page was opened: the address may have changed on another iPhone, or that one saves now.
    func refresh() async {
        guard person != nil else { return }
        do throws(ServerProblem) {
            try await take(AccountServer.shared.send(.person, for: ServerPerson.self))
            await app.keeper.checkDevice()
        } catch {
            app.keeper.failed(error)
        }
    }

    private func take(_ user: ServerPerson) throws(ServerProblem) {
        guard user.id == person?.id else { throw .other(status: 200, "another person") }
        let new = Person(user)
        guard new != person else { return }
        withAnimation { person = new }
        save()
    }

    func changePassword(_ password: String) async throws(ServerProblem) {
        do throws(ServerProblem) {
            try await AccountServer.shared.send(.newPassword(password))
        } catch {
            if error != .samePassword { throw error }
        }
        note("new password")
    }

    /// The code from the new address was right.
    func changedEmail(_ session: ServerSession) async throws(ServerProblem) {
        guard session.user.id == person?.id else { throw .badCode }
        await AccountServer.shared.take(session)
        try take(session.user)
        note("new email")
    }

    /// Google's page, then this account can also be opened with it. False: closed without choosing.
    func connectGoogle() async throws(ServerProblem) -> Bool {
        guard let before = person, let proof = try await GooglePage.ask() else { return false }
        let server = AccountServer.shared
        let session = try await server.send(.google(idToken: proof.idToken, accessToken: proof.accessToken, nonce: proof.nonce,
                                                    connecting: true), for: ServerSession.self)
        guard session.user.id == person?.id else { throw .googleTaken }
        await server.take(session)
        // Only one Google account opens this one.
        for old in before.googleIDs { try await server.send(.disconnect(old)) }
        try take(await server.send(.person, for: ServerPerson.self))
        note(before.hasGoogle ? "another Google account" : "Google connected")
        return true
    }

    /// Whether the email and a password open this account, too (0.55.0).
    func opensWithPassword() async throws(ServerProblem) -> Bool {
        try await AccountServer.shared.send(.opensWithPassword, for: Bool.self)
    }

    func disconnectGoogle() async throws(ServerProblem) {
        guard person != nil else { return }
        // The one way in stays.
        guard try await opensWithPassword() else { throw .other(status: 200, "no password") }
        let now = try await AccountServer.shared.send(.person, for: ServerPerson.self)
        for id in now.googleIDs { try await AccountServer.shared.send(.disconnect(id)) }
        try take(await AccountServer.shared.send(.person, for: ServerPerson.self))
        note("Google disconnected")
    }

    /// The server refused the keys: the account is gone, or has a new password. The music goes on; Welcome comes
    /// the next time Vela is opened.
    func sessionEnded() {
        guard person != nil, !needsLibrary else { return }
        isSessionOver = true
        note("session is over")
    }

    // MARK: Signing out

    func signOut() async {
        note("signing out")
        app.keeper.stop()
        Task { await AccountServer.shared.signOut() }
        await leave()
    }

    func delete() async throws(ServerProblem) {
        note("deleting the account")
        try await AccountServer.shared.send(.deleteAccount)
        app.keeper.stop()
        await AccountServer.shared.forget()
        await leave()
        await AppCache.Usage.shared.clear()
    }

    /// Welcome first, then the library leaves behind it.
    private func leave() async {
        _ = app.player.remotePause()
        mustClear = true
        withAnimation(Self.fade) { person = nil }
        save()
        try? await Task.sleep(for: .milliseconds(450))
        clear()
        await clearing?.value
    }

    private func clear() {
        guard clearing == nil else { return }
        clearing = Task {
            await app.removeEverything()
            mustClear = false
            save()
            clearing = nil
        }
    }
}
