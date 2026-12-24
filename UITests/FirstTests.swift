import XCTest

/// 0.53.0 in the simulator, on an app that was never opened: the first start, the name, the empty pages.
/// `QUEUE_TEST` isn't set, so nothing is made up. The app is uninstalled before each of these.
final class FirstTests: XCTestCase {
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
        let button = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", word)).firstMatch
        guard button.waitForExistence(timeout: timeout) else { note("MISSING button \(word)"); return false }
        note("\(word): \(button.frame) \(button.isEnabled)")
        button.tap(); sleep(wait)
        return true
    }
    @MainActor private func start() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLocale", "en_GB"]
        app.launch(); sleep(3)
        return app
    }

    /// Everything filled in.
    @MainActor func testFirst() {
        var app = start()
        shot(app, "01 welcome")
        press(app, "Get started", wait: 2); shot(app, "02 name, empty")
        note("keyboard \(app.keyboards.firstMatch.frame)")
        app.typeText("mara lind"); sleep(1); shot(app, "03 name, typed")
        press(app, "Continue", wait: 2); shot(app, "04 bring your music")

        press(app, "Import music", wait: 2); shot(app, "05 import"); back(app)
        shot(app, "06 back again")

        press(app, "Pick a few artists", wait: 6); shot(app, "07 artists")
        for x in [74, 201, 328] as [CGFloat] { at(app, x, 310).tap(); usleep(700_000) }
        shot(app, "08 three picked"); sleep(5); shot(app, "09 similar ones")
        let field = app.textFields.firstMatch
        field.tap(); sleep(1); field.typeText("radiohead"); sleep(4); shot(app, "10 search")
        at(app, 74, 310).tap(); sleep(4); shot(app, "11 found one picked")
        at(app, 200, 650).press(forDuration: 0.05, thenDragTo: at(app, 200, 250), withVelocity: .slow, thenHoldForDuration: 0.3); sleep(2)
        shot(app, "12 scrolled")
        press(app, "Continue with", wait: 2); shot(app, "13 four picked")

        // Closed on the way: from the beginning, and nothing is lost.
        app.terminate(); app = start(); shot(app, "14 opened again")
        press(app, "Get started", wait: 2); shot(app, "15 the name is still there")
        press(app, "Continue", wait: 2)
        press(app, "Done", wait: 0); usleep(300_000); shot(app, "16 home, coming")
        for (n, wait) in ([2, 8, 20, 20] as [UInt32]).enumerated() { sleep(wait); shot(app, "17 home \(n)") }

        app.buttons["Library"].firstMatch.tap(); sleep(2); shot(app, "18 library")
        app.descendants(matching: .any)["Profile"].firstMatch.tap(); sleep(2); shot(app, "19 settings")
        press(app, "Edit profile", wait: 2); shot(app, "20 card")
        let name = app.textFields.firstMatch
        name.tap(); sleep(2); shot(app, "21 card and keyboard")
        name.typeText(" two"); sleep(1); press(app, "Save", wait: 2); shot(app, "22 saved")
        back(app)
        press(app, "New playlist", wait: 2); app.typeText("Road trip\n"); sleep(3); shot(app, "23 own playlist, empty")
        back(app); shot(app, "24 library with it")

        app.terminate(); app = start(); shot(app, "25 opened a third time")
        app.terminate()
    }

    /// Everything skipped.
    @MainActor func testSkip() {
        let app = start()
        press(app, "Get started", wait: 2)
        press(app, "Skip", wait: 2); shot(app, "01 bring your music")
        press(app, "Start with an empty library", wait: 4); shot(app, "02 home")
        app.buttons["Library"].firstMatch.tap(); sleep(2); shot(app, "03 library")
        app.descendants(matching: .any)["Profile"].firstMatch.tap(); sleep(2); shot(app, "04 settings")
        press(app, "Your listening", wait: 3); shot(app, "05 your listening")
        press(app, "Import your history", wait: 2); shot(app, "06 import"); back(app); back(app)
        press(app, "Add your name", wait: 2); shot(app, "07 card")
        at(app, 200, 300).tap(); sleep(2); back(app)
        press(app, "New playlist", wait: 2); app.typeText("Road trip\n"); sleep(3); shot(app, "08 own playlist without a name"); back(app)
        app.buttons["Search"].firstMatch.tap(); sleep(2); shot(app, "09 search")
        app.textFields.firstMatch.tap(); sleep(2); shot(app, "10 search and keyboard")
        app.buttons["Home"].firstMatch.tap(); sleep(2)
        press(app, "Pick artists", wait: 6); shot(app, "11 artists from Home")
        at(app, 74, 310).tap(); sleep(1); press(app, "Continue with", wait: 3); shot(app, "12 home, mixes coming")
        sleep(25); shot(app, "13 home, a mix")
        app.terminate()
    }
}
