import XCTest

/// 0.59.0 in the simulator: one queue with a pretend laptop (`Tools/Test/server.py`, `Laptop`).
final class DeviceTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    @MainActor private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    private func note(_ s: String) { print("RESULT \(Date().formatted(date: .omitted, time: .standard)) \(s)") }
    @MainActor private func at(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }
    @MainActor @discardableResult
    private func press(_ app: XCUIApplication, _ word: String, wait: Double = 1) -> Bool {
        let all = app.buttons.matching(NSPredicate(format: "label == %@", word))
        guard all.firstMatch.waitForExistence(timeout: 6) else { note("MISSING button \(word)"); return false }
        let button = all.allElementsBoundByIndex.first { $0.isHittable } ?? all.firstMatch
        note("press \(word) \(button.frame)"); button.tap(); usleep(UInt32(wait * 1_000_000))
        return true
    }
    @MainActor private func next(_ app: XCUIApplication) { at(app, 310, 738).tap(); sleep(2) }
    @MainActor private func server(_ path: String) {
        let done = expectation(description: path)
        Task.detached {
            let data = try? await URLSession.shared.data(from: URL(string: "http://127.0.0.1:8787/test/\(path)")!).0
            print("RESULT server \(path): \(data.map { String(decoding: $0, as: UTF8.self) } ?? "no answer")")
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
    }
    private static let me = "two@example.com"
    @MainActor private func laptop(_ what: String, wait: Double = 1.5) { server("laptop?email=\(Self.me)&do=\(what)"); usleep(UInt32(wait * 1_000_000)) }
    private func lock(_ name: String) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("vela.lock.\(name)" as CFString), nil, nil, true)
    }
    @MainActor private func notNow(_ app: XCUIApplication) {
        let ios = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<5 {
            for button in [app.buttons["Not Now"].firstMatch, ios.buttons["Not Now"].firstMatch] where button.exists { button.tap(); sleep(2); return }
            usleep(700_000)
        }
    }
    @MainActor private func start(_ env: [String: String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLocale", "en_GB"]
        app.launchEnvironment = env.merging(["GIVE": "1"]) { $1 }
        app.launch(); sleep(3)
        return app
    }
    @MainActor private func signIn(_ app: XCUIApplication) {
        server("person?email=\(Self.me)")
        press(app, "Continue with email", wait: 2)
        let keyboard = app.keyboards.firstMatch; _ = keyboard.waitForExistence(timeout: 30); sleep(1)
        if let tip = app.buttons.matching(NSPredicate(format: "label == 'Continue'")).allElementsBoundByIndex.first(where: { $0.frame.minY > 600 }) { tip.tap(); sleep(1) }
        press(app, "I already have an account", wait: 3)
        app.typeText(Self.me + "\n"); sleep(1); app.typeText("password11"); sleep(1)
        press(app, "Sign in", wait: 5); notNow(app)
        for word in ["Skip", "Start with an empty library"] where app.buttons.matching(NSPredicate(format: "label CONTAINS %@", word)).firstMatch.exists {
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", word)).firstMatch.tap(); sleep(3)
        }
    }
    @MainActor private func openPlayer(_ app: XCUIApplication) { at(app, 150, 765).tap(); sleep(2) }
    @MainActor private func menu(_ app: XCUIApplication, _ name: String? = nil, _ choice: String) {
        press(app, "Output device", wait: 1.2); if let name { shot(app, name) }
        press(app, choice, wait: 3)
    }
    @MainActor private func waitForMix(_ timeout: TimeInterval = 60) {
        let mix = XCTDarwinNotificationExpectation(notificationName: "vela.mix")
        note("mix began: \(XCTWaiter.wait(for: [mix], timeout: timeout) == .completed)")
    }

    /// The menu, the buttons in both directions, moving, the small player, the queue, and leaving.
    @MainActor func testDevices() {
        var app = start(["QUEUE_TEST": "devices"])
        signIn(app); shot(app, "01 home, signed in"); server("state")
        openPlayer(app); shot(app, "02 player, alone")
        press(app, "Output device", wait: 2); shot(app, "03 Apple's list, directly"); at(app, 200, 300).tap(); sleep(2); shot(app, "03b closed")

        laptop("come", wait: 2); shot(app, "04 the laptop is open")
        press(app, "Output device", wait: 0); for n in 1...3 { shot(app, "05 menu opens \(n)") }
        sleep(1); shot(app, "06 menu"); at(app, 200, 200).tap(); sleep(1); shot(app, "07 closed by a tap beside it")
        press(app, "Output device", wait: 1); let row = app.buttons["AirPlay & Bluetooth"].firstMatch; note("AirPlay row \(row.exists) \(row.exists ? "\(row.frame)" : "")")
        if row.exists { at(app, row.frame.minX + 30, row.frame.midY).tap() }; sleep(3); note("the menu closed: \(!app.buttons["This iPhone"].firstMatch.exists)"); shot(app, "08 Apple's list from the row, left"); at(app, 200, 300).tap(); sleep(2)
        press(app, "Output device", wait: 1); if row.exists { at(app, row.frame.maxX - 25, row.frame.midY).tap() }; sleep(3); note("the menu closed: \(!app.buttons["This iPhone"].firstMatch.exists)"); shot(app, "09 from the row, right"); at(app, 200, 300).tap(); sleep(2)

        press(app, "Play", wait: 4); shot(app, "10 plays here"); laptop("state")
        if !app.buttons["Output device"].firstMatch.exists { note("MISSING player"); openPlayer(app) }
        laptop("press&button=pause"); shot(app, "11 paused from the laptop"); laptop("press&button=play"); laptop("press&button=next", wait: 3); shot(app, "12 next from the laptop"); laptop("state")
        menu(app, "13 menu, plays here", "Laptop"); shot(app, "14 plays on the laptop"); laptop("state")
        press(app, "Output device", wait: 1.2); shot(app, "15 menu, laptop lit"); at(app, 200, 200).tap(); sleep(1)
        press(app, "Pause", wait: 2); shot(app, "16 paused there from here"); laptop("state"); press(app, "Play", wait: 2); laptop("state")
        next(app); shot(app, "17 next there from here"); laptop("state")
        at(app, 100, 657).press(forDuration: 0.1, thenDragTo: at(app, 240, 657)); sleep(2); shot(app, "18 dragged"); laptop("state")
        press(app, "Queue", wait: 2); shot(app, "19 queue"); at(app, 380, 640).press(forDuration: 0.6, thenDragTo: at(app, 380, 560)); sleep(2); shot(app, "19b a song moved"); laptop("state"); press(app, "Queue", wait: 2)
        press(app, "Lyrics", wait: 3); shot(app, "20 lyrics"); press(app, "Lyrics", wait: 2)
        at(app, 201, 150).press(forDuration: 0.05, thenDragTo: at(app, 201, 700)); sleep(2); shot(app, "21 small player"); XCUIDevice.shared.appearance = .light; sleep(2); shot(app, "22 small player, light"); XCUIDevice.shared.appearance = .dark; sleep(1)
        app.buttons["Library"].firstMatch.tap(); sleep(1); shot(app, "23 library"); app.buttons["Home"].firstMatch.tap(); sleep(1)

        // Music chosen here plays there.
        app.buttons["Search"].firstMatch.tap(); sleep(2); at(app, 200, 92).tap(); sleep(3); app.typeText("blinding lights the weeknd\n"); sleep(7); shot(app, "24 found")
        at(app, 150, 164).tap(); sleep(4); shot(app, "25 chosen here"); laptop("state")
        openPlayer(app); shot(app, "26 player"); menu(app, nil, "This iPhone"); shot(app, "27 back here"); laptop("state"); sleep(2); laptop("state")

        // The lock screen, in front and in the background; the laptop's buttons while Vela is in the background.
        menu(app, nil, "Laptop"); lock("play"); sleep(4); shot(app, "28 play on the lock screen"); laptop("state")
        XCUIDevice.shared.press(.home); sleep(4); laptop("press&button=pause", wait: 2); laptop("state"); laptop("press&button=play", wait: 2); laptop("state"); sleep(30); laptop("state"); server("state")
        laptop("here", wait: 3); laptop("state"); sleep(3); lock("play"); sleep(5); laptop("state")
        laptop("press&button=pause", wait: 30); server("state"); laptop("state"); app.activate(); sleep(4); shot(app, "29 in front again"); server("state")

        // New music there while this one plays; then the laptop closes, and is gone without a word.
        press(app, "Play", wait: 2); laptop("new", wait: 4); shot(app, "30 the laptop's new music, here"); laptop("state")
        laptop("here", wait: 2); shot(app, "31 the laptop took it"); laptop("bye", wait: 2); shot(app, "32 Vela closed there"); press(app, "Play", wait: 3); shot(app, "33 goes on here")
        laptop("come", wait: 2); laptop("here", wait: 3); laptop("lost", wait: 4); shot(app, "34 lost"); sleep(8); shot(app, "35 gone"); laptop("come", wait: 2); laptop("play", wait: 3); shot(app, "36 it plays there")
        // Opened again while it plays there.
        app.terminate(); sleep(1); app = start(["QUEUE_TEST": "again", "AGAIN": "1"]); sleep(3); shot(app, "37 opened again"); openPlayer(app); shot(app, "38 its player")
        menu(app, nil, "This iPhone"); shot(app, "39 here"); laptop("state")
        app.terminate()
    }

    /// Crossfade and the DJ, and similar songs, while the music moves.
    @MainActor func testMixes() {
        let app = start(["QUEUE_TEST": "mixes", "CROSSFADE": "1", "LENGTH": "8", "POSITION": "55", "SIMILAR": "1"])
        signIn(app); laptop("come", wait: 2); openPlayer(app); press(app, "Play", wait: 0)
        waitForMix(); sleep(2); shot(app, "01 mix"); laptop("state", wait: 0); laptop("press&button=next", wait: 3); shot(app, "02 next from there in the mix"); laptop("state")
        at(app, 100, 657).press(forDuration: 0.1, thenDragTo: at(app, 235, 657)); waitForMix(); sleep(2)
        menu(app, "03 menu in a mix", "Laptop"); shot(app, "04 moved in a mix"); laptop("state"); sleep(3); shot(app, "05 later")
        laptop("press&button=seek&s=58", wait: 1); menu(app, nil, "This iPhone"); shot(app, "06 here again"); laptop("state")
        waitForMix(); sleep(3); shot(app, "07 its mix"); laptop("here&s=0", wait: 3); shot(app, "08 taken in the mix"); laptop("state")
        menu(app, nil, "This iPhone"); laptop("press&button=pause", wait: 2); laptop("press&button=play", wait: 2); laptop("state")
        waitForMix(100); sleep(3); laptop("press&button=pause", wait: 2); shot(app, "09 paused in a mix"); laptop("press&button=play", wait: 12); shot(app, "10 after it"); laptop("state")

        // One song and its similar ones.
        at(app, 201, 150).press(forDuration: 0.05, thenDragTo: at(app, 201, 700)); sleep(2)
        app.buttons["Search"].firstMatch.tap(); sleep(2); at(app, 200, 92).tap(); sleep(3); app.typeText("blinding lights the weeknd\n"); sleep(7); at(app, 150, 164).tap(); sleep(15)
        openPlayer(app); press(app, "Queue", wait: 2); shot(app, "11 similar songs here"); press(app, "Queue", wait: 2); laptop("state")
        menu(app, nil, "Laptop"); laptop("state"); laptop("press&button=next", wait: 1); laptop("press&button=next", wait: 1)
        menu(app, nil, "This iPhone"); laptop("state"); for _ in 0..<3 { next(app) }; sleep(8)
        press(app, "Queue", wait: 2); shot(app, "12 more similar songs"); press(app, "Queue", wait: 2); laptop("state")
        // Signed out while the laptop plays.
        menu(app, nil, "Laptop"); at(app, 201, 150).press(forDuration: 0.05, thenDragTo: at(app, 201, 700)); sleep(2)
        app.buttons["Library"].firstMatch.tap(); sleep(1); app.descendants(matching: .any)["Profile"].firstMatch.tap(); sleep(2)
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", Self.me)).firstMatch.tap(); sleep(2); press(app, "Sign out", wait: 2); shot(app, "13 sign out?")
        app.alerts.buttons["Sign out"].firstMatch.tap(); sleep(3); shot(app, "14 welcome"); laptop("state"); server("state")
        app.terminate()
    }

    /// What the first two didn't reach: Apple's list from the menu, the laptop's queue changed from here, similar songs.
    @MainActor func testRest() {
        let app = start(["QUEUE_TEST": "rest", "SIMILAR": "1"])
        signIn(app); laptop("come", wait: 2); openPlayer(app)
        for x in [110.0, 200.0, 300.0] {
            press(app, "Output device", wait: 1.5); at(app, x, 761).tap(); sleep(4)
            note("AirPlay row at \(x): the menu closed \(!app.buttons["This iPhone"].firstMatch.exists)"); shot(app, "01 Apple's list \(Int(x))")
            at(app, 200, 300).tap(); sleep(2); shot(app, "01b after \(Int(x))")
        }
        press(app, "Play", wait: 3); menu(app, nil, "Laptop"); press(app, "Queue", wait: 2); shot(app, "02 queue there")
        at(app, 362, 416).press(forDuration: 0.5, thenDragTo: at(app, 362, 300)); sleep(3); shot(app, "03 moved"); laptop("state")
        at(app, 200, 350).press(forDuration: 0.05, thenDragTo: at(app, 20, 350)); sleep(3); shot(app, "04 swiped"); laptop("state")
        at(app, 150, 300).tap(); sleep(3); shot(app, "05 another song from the queue"); laptop("state")
        press(app, "Queue", wait: 2); press(app, "More options", wait: 2); shot(app, "06 more, timer grey"); at(app, 60, 200).tap(); sleep(2)
        menu(app, nil, "This iPhone"); laptop("state")
        at(app, 201, 150).press(forDuration: 0.05, thenDragTo: at(app, 201, 700)); sleep(2)
        app.buttons["Search"].firstMatch.tap(); sleep(3)
        for _ in 0..<4 where !app.keyboards.firstMatch.exists { at(app, 200, 92).tap(); _ = app.keyboards.firstMatch.waitForExistence(timeout: 15) }
        sleep(1); shot(app, "07 search"); app.typeText("blinding lights the weeknd\n"); sleep(7); at(app, 150, 164).tap(); sleep(15)
        openPlayer(app); press(app, "Queue", wait: 2); shot(app, "08 similar songs here"); press(app, "Queue", wait: 2); laptop("state")
        menu(app, nil, "Laptop"); laptop("state"); laptop("press&button=next", wait: 1); laptop("press&button=next", wait: 2); shot(app, "09 two further there")
        menu(app, nil, "This iPhone"); laptop("state"); for _ in 0..<5 { next(app) }; sleep(10)
        press(app, "Queue", wait: 2); shot(app, "10 more similar songs"); press(app, "Queue", wait: 2); laptop("state")
        app.terminate()
    }
}
