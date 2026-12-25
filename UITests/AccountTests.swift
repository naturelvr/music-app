import XCTest

/// 0.54.0 in the simulator, with `Tools/Test/server.py` as the server. Every code is 481923.
final class AccountTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    @MainActor private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    private func note(_ s: String) { print("RESULT \(Date().formatted(date: .omitted, time: .standard)) \(s)") }
    @MainActor private func at(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }
    @MainActor private func back(_ app: XCUIApplication) { at(app, 38, 84).tap(); sleep(1) }
    @MainActor @discardableResult
    private func press(_ app: XCUIApplication, _ word: String, wait: UInt32 = 1, timeout: TimeInterval = 6) -> Bool {
        let all = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", word))
        guard all.firstMatch.waitForExistence(timeout: timeout) else { note("MISSING button \(word)"); return false }
        // The keyboard's first tip has a "Continue", too.
        let button = all.allElementsBoundByIndex.first { $0.isHittable && !($0.label == "Continue" && $0.frame.minY > 600) } ?? all.firstMatch
        note("\(word): \(button.frame) \(button.isEnabled)")
        button.tap(); sleep(wait)
        return true
    }
    @MainActor private func alert(_ app: XCUIApplication, _ word: String, wait: UInt32 = 2) {
        let button = app.alerts.buttons[word].firstMatch
        guard button.waitForExistence(timeout: 12) else { note("MISSING alert \(word)"); return }
        note("alert: \(app.alerts.firstMatch.staticTexts.allElementsBoundByIndex.map { $0.label })")
        button.tap(); sleep(wait)
    }
    /// The first keyboard comes seconds late on GitHub's Macs, and what is typed before it is lost.
    @MainActor private func closeTip(_ app: XCUIApplication) {
        let keyboard = app.keyboards.firstMatch
        if keyboard.waitForExistence(timeout: 20) { note("keyboard \(keyboard.frame)") } else { note("MISSING keyboard"); field(app, "Email").tap(); _ = keyboard.waitForExistence(timeout: 30) }
        sleep(1)
        let tip = app.buttons.matching(NSPredicate(format: "label == 'Continue'")).allElementsBoundByIndex.first { $0.frame.minY > 600 }
        if let tip { tip.tap(); sleep(1) }
    }
    /// iOS offers to save the password, some seconds after the page with it is gone.
    @MainActor private func notNow(_ app: XCUIApplication, _ name: String = "") {
        let ios = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<4 {
            for button in [app.buttons["Not Now"].firstMatch, ios.buttons["Not Now"].firstMatch] where button.exists {
                if !name.isEmpty { shot(app, name) }
                note("Not Now"); button.tap(); sleep(2)
                return
            }
            usleep(700_000)
        }
        note("no question about the password")
    }
    @MainActor private func texts(_ app: XCUIApplication) -> [String] { app.staticTexts.allElementsBoundByIndex.prefix(24).map { $0.label } }

    @MainActor private func start(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLocale", "en_GB"] + arguments
        app.launch(); sleep(3)
        return app
    }
    /// The stand-in server: what it has, or how it behaves.
    @MainActor private func server(_ path: String) {
        let done = expectation(description: path)
        Task.detached {
            let data = try? await URLSession.shared.data(from: URL(string: "http://127.0.0.1:8787/test/\(path)")!).0
            print("RESULT server \(path): \(data.map { String(decoding: $0, as: UTF8.self) } ?? "no answer")")
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
    }
    @MainActor private func field(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND (elementType == 49 OR elementType == 50)", name)).firstMatch
    }
    @MainActor private func openAccount(_ app: XCUIApplication) {
        app.buttons["Library"].firstMatch.tap(); sleep(1)
        app.descendants(matching: .any)["Profile"].firstMatch.tap(); sleep(2)
    }
    @MainActor private func signUp(_ app: XCUIApplication, _ email: String, _ password: String) {
        press(app, "Continue with email", wait: 2); closeTip(app)
        app.typeText(email + "\n"); sleep(1); app.typeText(password); sleep(1)
    }

    /// A new account with email, its library, and everything on the Account page.
    @MainActor func testAccount() {
        var app = start()
        shot(app, "01 welcome")
        press(app, "Continue with email", wait: 2); closeTip(app); shot(app, "02 create, empty")
        app.typeText("mara@example.com\n"); sleep(1); app.typeText("short"); sleep(1); shot(app, "03 create, too short")
        press(app, "Show password"); app.typeText("er but now long"); sleep(1); shot(app, "04 create, shown")
        press(app, "Hide password"); app.typeText("1"); sleep(1); shot(app, "05 create, hidden again"); note("password \(field(app, "Password").value ?? "")")
        press(app, "Create account", wait: 3); notNow(app, "05b save password"); shot(app, "06 code")
        app.typeText("481"); usleep(400_000); shot(app, "07 code, three"); app.typeText("000"); sleep(2); shot(app, "08 code, wrong")
        back(app); shot(app, "09 back at create"); press(app, "Create account", wait: 3); notNow(app); shot(app, "10 code again, less time")
        app.typeText("481923"); sleep(4); shot(app, "11 name")
        closeTip(app); app.typeText("mara lind"); press(app, "Continue", wait: 2); shot(app, "12 bring your music")

        press(app, "Open a backup", wait: 4)
        let file = app.cells.matching(NSPredicate(format: "label CONTAINS 'vela-backup'")).firstMatch
        if !file.waitForExistence(timeout: 5) {
            press(app, "Browse", wait: 2)
            let place = app.cells.matching(NSPredicate(format: "label CONTAINS 'On My iPhone'")).firstMatch
            if !file.exists, place.waitForExistence(timeout: 4) { place.tap(); sleep(2) }
        }
        if file.waitForExistence(timeout: 5) { file.tap(); sleep(3) } else { note("MISSING file"); press(app, "Cancel") }
        alert(app, "Import", wait: 3); shot(app, "13 backup added")
        press(app, "Done", wait: 6); shot(app, "14 home"); server("state")

        openAccount(app); shot(app, "15 settings"); press(app, "mara@example.com", wait: 2); shot(app, "16 account"); note("\(texts(app))")
        press(app, "Name and photo", wait: 2); shot(app, "17 name card"); at(app, 200, 250).tap(); sleep(2)

        // A new email.
        press(app, "Email", wait: 2); app.typeText("new@example.com"); sleep(1); shot(app, "18 new email")
        server("wait?s=0")
        press(app, "Continue", wait: 3); shot(app, "19 its code"); app.typeText("481923"); sleep(3); shot(app, "20 account, new email"); note("\(texts(app))")
        press(app, "Change password", wait: 2); app.typeText("anotherone2"); sleep(1); shot(app, "21 change password"); press(app, "Save", wait: 3); notNow(app); shot(app, "22 account again")

        // No connection: said there, saved later by itself.
        server("down?on=1"); back(app); back(app)
        press(app, "New playlist", wait: 2); app.typeText("Offline\n"); sleep(7); back(app)
        openAccount(app); press(app, "new@example.com", wait: 3); shot(app, "25 waiting")
        press(app, "Delete account", wait: 1); shot(app, "26 delete?"); alert(app, "Delete", wait: 3); shot(app, "27 not deleted")
        press(app, "Sign out", wait: 3); shot(app, "28 sign out, not saved"); alert(app, "Cancel")
        server("down?on=0"); sleep(14); shot(app, "29 saved by itself"); server("state")

        // The keys ran out.
        server("expire"); back(app); press(app, "new@example.com", wait: 3); shot(app, "30 with new keys")
        press(app, "Sign out", wait: 3); shot(app, "31 sign out?"); alert(app, "Sign out", wait: 1); shot(app, "32 welcome, coming"); sleep(2); shot(app, "33 welcome")
        app.terminate(); app = start(); shot(app, "34 opened again, signed out")

        press(app, "Continue with email", wait: 2); press(app, "I already have an account", wait: 2); shot(app, "35 sign in")
        press(app, "Forgot password?"); shot(app, "36 email first")
        app.typeText("new@example.com\n"); sleep(1); app.typeText("wrong password"); sleep(1); press(app, "Sign in", wait: 2); shot(app, "37 wrong")
        press(app, "Forgot password?", wait: 3); notNow(app); shot(app, "38 code for a new password"); app.typeText("481923"); sleep(3); shot(app, "39 new password")
        server("slow?s=0.6")
        app.typeText("thirdone333"); sleep(1); press(app, "Save and sign in", wait: 0)
        for n in 0..<14 { usleep(350_000); shot(app, "40 hi \(n)") }
        server("slow?s=0")
        notNow(app); sleep(2); shot(app, "41 home"); app.buttons["Library"].firstMatch.tap(); sleep(2); shot(app, "42 the library is back")
        app.terminate(); app = start(); shot(app, "43 opened again, signed in")
        app.buttons["Library"].firstMatch.tap(); sleep(3); server("state")

        // Taken.
        openAccount(app); press(app, "new@example.com", wait: 3); shot(app, "44 account")
        app.terminate()
    }

    /// What another device does comes here while Vela is open, and the other way round (0.58.0).
    @MainActor func testSync() {
        let me = "sync@example.com"
        func other(_ what: String, _ name: String = "") { server("other?email=\(me)&do=\(what)&name=\(name)") }
        func comes(_ app: XCUIApplication, _ word: String, gone: Bool = false, _ name: String) {
            let began = Date(), text = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", word)).firstMatch
            while text.exists == gone, Date().timeIntervalSince(began) < 15 { usleep(200_000) }
            note("\(text.exists != gone ? "ok" : "MISSING") \(name): \(gone ? "gone" : "there") after \(String(format: "%.1f", Date().timeIntervalSince(began))) s"); shot(app, name)
        }
        var app = start()
        signUp(app, me, "password88"); press(app, "Create account", wait: 3); notNow(app); app.typeText("481923"); sleep(4)
        closeTip(app); app.typeText("Mara"); press(app, "Continue", wait: 2); press(app, "Start with an empty library", wait: 4)
        app.buttons["Library"].firstMatch.tap(); sleep(2)
        press(app, "New playlist", wait: 2); app.typeText("Road\n"); sleep(3); shot(app, "01 own playlist"); back(app); sleep(6); server("state")

        // Library is open.
        other("new", "Computer"); comes(app, "Computer", "02 a playlist from another device")
        other("like"); sleep(3); shot(app, "03 a like from there")
        other("colour", "FF3B30"); sleep(3); shot(app, "04 red from there")

        // Its page is open.
        press(app, "Computer", wait: 3); shot(app, "05 its page")
        other("add", "Computer"); comes(app, "Added elsewhere", "06 a song more")
        other("rename", "Computer"); comes(app, "Computer two", "07 another name")
        at(app, 150, 640).press(forDuration: 1.0); sleep(2); shot(app, "08 a menu or not"); at(app, 380, 20).tap(); sleep(2)
        other("delete", "Computer%20two"); comes(app, "Computer two", gone: true, "09 deleted: back in Library"); note("\(texts(app))")

        // The edit card is open.
        other("new", "Card"); comes(app, "Card", "10 another one"); press(app, "Card", wait: 3)
        press(app, "More", wait: 2); shot(app, "11 its menu"); press(app, "details", wait: 3); shot(app, "12 name and details")
        other("delete", "Card"); sleep(4); shot(app, "13 deleted under the card"); note("\(texts(app))")

        // Both without knowing of each other.
        server("down?on=1"); press(app, "New playlist", wait: 2); app.typeText("Offline\n"); sleep(7); back(app); sleep(1)
        server("down?on=0"); other("new", "Meanwhile"); XCUIDevice.shared.press(.home); sleep(3); app.activate(); sleep(8); shot(app, "14 both"); server("state")

        openAccount(app); shot(app, "15 settings"); press(app, me, wait: 3); shot(app, "16 account"); note("\(texts(app))")
        // The other device changes the name; and one that didn't sync until now opens it.
        other("name", "Noa"); sleep(3); back(app); shot(app, "17 name from there")
        app.terminate(); server("old"); other("like"); app = start(); sleep(5); server("state")
        app.buttons["Library"].firstMatch.tap(); sleep(2); shot(app, "18 opened again")

        openAccount(app); press(app, me, wait: 3); press(app, "Sign out", wait: 3); shot(app, "19 sign out?"); alert(app, "Sign out", wait: 4); shot(app, "20 welcome")
        press(app, "Continue with email", wait: 2); press(app, "I already have an account", wait: 3)
        app.typeText(me + "\n"); sleep(1); app.typeText("password88"); sleep(1); press(app, "Sign in", wait: 5); notNow(app)
        app.buttons["Library"].firstMatch.tap(); sleep(3); shot(app, "21 the library is back"); server("state"); app.terminate()
    }

    /// An iPhone with music from before there were accounts.
    @MainActor func testUpdate() {
        var app = start()
        shot(app, "01 welcome with music"); note("\(texts(app))")
        signUp(app, "second@example.com", "password22"); press(app, "Create account", wait: 3); notNow(app); app.typeText("481923"); sleep(4)
        shot(app, "02 straight to home"); sleep(3); server("state")
        app.buttons["Library"].firstMatch.tap(); sleep(2); shot(app, "03 library")

        openAccount(app); shot(app, "04 settings"); press(app, "second@example.com", wait: 3); shot(app, "05 account")
        press(app, "Delete account"); alert(app, "Delete", wait: 4); shot(app, "06 deleted"); server("state")
        app.terminate(); app = start(); shot(app, "07 opened again")

        // Used already, from another iPhone.
        signUp(app, "third@example.com", "password33"); press(app, "Create account", wait: 3); notNow(app); app.typeText("481923"); sleep(4)
        press(app, "Skip", wait: 2); press(app, "Start with an empty library", wait: 3); shot(app, "08 home, empty")
        openAccount(app); press(app, "third@example.com", wait: 2); press(app, "Sign out", wait: 2); alert(app, "Sign out", wait: 3)
        signUp(app, "third@example.com", "password44"); press(app, "Create account", wait: 3); notNow(app); shot(app, "09 taken")
        press(app, "Sign in instead", wait: 2); shot(app, "10 sign in with the email there"); app.typeText("password33"); sleep(1); press(app, "Sign in", wait: 4); notNow(app); shot(app, "11 home")
        app.terminate()
    }

    @MainActor func testGoogle() {
        let ios = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var app = start()
        app.buttons["Continue with Google"].firstMatch.tap(); sleep(2)
        _ = ios.alerts.firstMatch.waitForExistence(timeout: 20); shot(ios, "01 iOS asks"); note("asks \(ios.alerts.firstMatch.staticTexts.allElementsBoundByIndex.map { $0.label })")
        ios.alerts.buttons["Cancel"].firstMatch.tap(); sleep(2); shot(app, "02 cancelled"); app.terminate()

        app = start(["-GOOGLE_STAND_IN", "YES"])
        func choose(_ name: String, shots: String) {
            if ios.alerts.buttons["Continue"].firstMatch.waitForExistence(timeout: 6) { ios.alerts.buttons["Continue"].firstMatch.tap() } else { note("MISSING iOS question") }
            sleep(4); shot(app, shots)
            let link = app.links[name].firstMatch
            if link.waitForExistence(timeout: 8) { link.tap() } else { note("MISSING \(name): \(texts(app))"); at(app, 100, 230).tap() }
        }
        app.buttons["Continue with Google"].firstMatch.tap(); choose("Mara Lind", shots: "03 the page"); sleep(3); shot(app, "04 bring your music, no name page")
        press(app, "Start with an empty library", wait: 4); openAccount(app); shot(app, "05 settings")
        press(app, "mara@example.com", wait: 3); shot(app, "06 account, Google only")
        // Google goes, a password first; then another Google account.
        press(app, "Google", wait: 2); shot(app, "07 disconnect, no password"); alert(app, "Disconnect", wait: 2); shot(app, "08 a password first")
        app.typeText("password77"); sleep(1); shot(app, "08b typed"); press(app, "Save and disconnect", wait: 3); notNow(app); shot(app, "09 disconnected"); server("state")
        press(app, "Google"); choose("Noa Berg", shots: "10 the page"); sleep(4); shot(app, "10b another one"); server("state")
        press(app, "Sign out", wait: 2); alert(app, "Sign out", wait: 3)

        // An account with a password gets Google and lets it go.
        signUp(app, "both@example.com", "password55"); press(app, "Create account", wait: 3); notNow(app); app.typeText("481923"); sleep(4)
        press(app, "Skip", wait: 2); press(app, "Start with an empty library", wait: 3); openAccount(app); press(app, "both@example.com", wait: 3); shot(app, "11 not connected")
        press(app, "Google"); choose("Noa Berg", shots: "12 the page"); sleep(4); shot(app, "13 taken")
        press(app, "Google"); choose("Mara Lind", shots: "14 the page"); sleep(4); shot(app, "15 connected"); server("state")
        press(app, "Google", wait: 2); shot(app, "16 disconnect?"); alert(app, "Disconnect", wait: 3); shot(app, "17 disconnected")
        press(app, "Google"); choose("Mara Lind", shots: "18 the page"); sleep(4)
        press(app, "Sign out", wait: 2); alert(app, "Sign out", wait: 3)
        app.buttons["Continue with Google"].firstMatch.tap(); choose("Mara Lind", shots: "19 the page"); sleep(1); shot(app, "20 hi"); sleep(3); shot(app, "21 home")
        app.terminate()
    }

    /// Artists from an empty Home, and what they bring is saved.
    @MainActor func testSkip() {
        var app = start()
        signUp(app, "skip@example.com", "password66"); press(app, "Create account", wait: 3); notNow(app); app.typeText("481923"); sleep(4)
        press(app, "Skip", wait: 2); press(app, "Start with an empty library", wait: 4); shot(app, "01 home")
        press(app, "Pick artists", wait: 6); shot(app, "02 artists")
        at(app, 74, 310).tap(); sleep(1); press(app, "Continue with", wait: 3); sleep(25); shot(app, "03 home, a mix"); server("state")
        // Deleted on another iPhone, or a new password there: the next time it is opened.
        openAccount(app); press(app, "skip@example.com", wait: 3); shot(app, "04 account")
        app.terminate(); app = start(); shot(app, "05 opened again")
        // Recent searches come back.
        app.buttons["Search"].firstMatch.tap(); sleep(2); at(app, 200, 92).tap(); sleep(2); app.typeText("radiohead\n"); sleep(5); shot(app, "06 found")
        at(app, 150, 230).tap(); sleep(4); shot(app, "07 opened"); back(app)
        app.buttons["Home"].firstMatch.tap(); sleep(1); app.buttons["Search"].firstMatch.tap(); sleep(2); shot(app, "08 recent searches")
        sleep(5); server("state"); app.buttons["Library"].firstMatch.tap(); sleep(2); app.buttons["Search"].firstMatch.tap(); sleep(2); shot(app, "08b left Search and back"); openAccount(app); press(app, "skip@example.com", wait: 3); press(app, "Sign out", wait: 3); alert(app, "Sign out", wait: 4)
        press(app, "Continue with email", wait: 2); press(app, "I already have an account", wait: 3); shot(app, "09 sign in")
        app.typeText("skip@example.com\n"); sleep(1); app.typeText("password66"); sleep(1); press(app, "Sign in", wait: 5); notNow(app); shot(app, "10 home again")
        app.buttons["Search"].firstMatch.tap(); sleep(2); shot(app, "11 recent searches are back"); note("\(texts(app))"); sleep(8); server("state"); app.terminate()
    }
}
