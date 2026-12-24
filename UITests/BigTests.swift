import XCTest

/// 0.52.0: a very large library. The app itself writes down when its main thread stands still.
final class BigTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    @MainActor private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    private func note(_ s: String) { print("RESULT \(Date().formatted(.iso8601.time(includingFractionalSeconds: true))) \(s)") }
    @MainActor private func at(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }
    @MainActor private func back(_ app: XCUIApplication) { at(app, 38, 84).tap(); sleep(2) }
    @MainActor private func fling(_ app: XCUIApplication, up: Bool = true, _ times: Int = 3) {
        for _ in 0..<times {
            at(app, 200, up ? 640 : 200).press(forDuration: 0.02, thenDragTo: at(app, 200, up ? 200 : 640), withVelocity: .fast, thenHoldForDuration: 0)
        }
        sleep(1)
    }
    /// One step: its name with the time, then a picture.
    @MainActor private func step(_ app: XCUIApplication, _ name: String, wait: UInt32 = 2, _ action: () -> Void) {
        note("> \(name)"); action(); sleep(wait); note("< \(name)"); shot(app, name)
    }
    @MainActor private func press(_ app: XCUIApplication, _ label: String) {
        let button = app.buttons[label].firstMatch
        guard button.waitForExistence(timeout: 5) else { return note("no button \(label)") }
        button.tap()
    }
    /// "3,000 songs" or 40.
    private var isSmall = false
    @MainActor private func launch(_ mode: String, wait: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment = ["QUEUE_TEST": "big", "SONG": "1", "BIG": mode, "KEEP": mode == "make" ? "0" : "1", "SIZE": isSmall ? "small" : "big"]
        app.launchArguments = ["-AppleLocale", "en_GB"]
        let done = XCTDarwinNotificationExpectation(notificationName: "vela.big")
        note("launch \(mode)")
        app.launch()
        if wait { note("\(mode) done: \(XCTWaiter().wait(for: [done], timeout: 150) == .completed)") }
        return app
    }
    @MainActor private func scrollSheet(_ app: XCUIApplication) {
        for _ in 0..<2 { at(app, 200, 640).press(forDuration: 0.02, thenDragTo: at(app, 200, 420), withVelocity: .fast, thenHoldForDuration: 0) }
    }

    @MainActor private func use() {
        var app = launch("make", wait: true); sleep(3); app.terminate(); sleep(1)
        app = launch("use", wait: false)
        XCTAssert(app.buttons["Play"].firstMatch.waitForExistence(timeout: 30)); sleep(5); shot(app, "00 home")
        step(app, "01 library") { app.buttons["Library"].firstMatch.tap() }
        step(app, "02 library scrolled") { fling(app); fling(app, up: false, 4) }
        step(app, "03 first playlist") { at(app, 200, 245).tap() }
        step(app, "04 playlist scrolled") { fling(app, 4) }
        step(app, "05 back to its top") { at(app, 200, 20).tap(); sleep(2); fling(app, up: false, 6) }
        // The top with the find bar: field at 132, songs from 650; the small player at 822.
        step(app, "06 find opens") { at(app, 200, 132).tap() }
        step(app, "07 find types") { app.typeText("number 12") }
        step(app, "08 find cleared") { app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 9)) }
        step(app, "09 keyboard closed") { fling(app, up: false, 1) }
        step(app, "10 a song plays", wait: 4) { at(app, 200, 650).tap() }
        step(app, "11 player", wait: 3) { at(app, 200, 822).tap() }
        for i in 1...3 { step(app, "12 next \(i)") { at(app, 310, 738).tap() } }
        step(app, "13 queue", wait: 3) { press(app, "Queue") }
        step(app, "14 queue scrolled") { scrollSheet(app) }
        step(app, "15 player closed") { at(app, 200, 40).press(forDuration: 0.05, thenDragTo: at(app, 200, 700)) }
        step(app, "16 song held") { at(app, 180, 722).press(forDuration: 1.2) }
        step(app, "17 picker", wait: 3) { press(app, "Add to playlist") }
        step(app, "18 picker scrolled") { scrollSheet(app) }
        step(app, "19 added to one") { at(app, 200, 560).tap() }
        step(app, "20 picker closed") { press(app, "Done") }
        step(app, "21 menu") { at(app, 363, 84).tap() }
        step(app, "22 edit list", wait: 3) { press(app, "Edit playlist") }
        step(app, "23 edit scrolled") { scrollSheet(app) }
        step(app, "24 edit closed") { press(app, "Cancel") }
        step(app, "25 back in library") { back(app) }
        step(app, "26 liked") { at(app, 200, 165).tap() }
        step(app, "27 liked scrolled") { fling(app, 4) }
        step(app, "28 back again") { back(app); fling(app, up: false, 2) }
        step(app, "29 settings") { app.descendants(matching: .any)["Profile"].firstMatch.tap() }
        step(app, "30 import page", wait: 3) { app.buttons.matching(NSPredicate(format: "label CONTAINS 'Import music'")).firstMatch.tap() }
        step(app, "31 back to settings") { back(app) }
        step(app, "32 your listening", wait: 4) { app.buttons.matching(NSPredicate(format: "label CONTAINS 'Your listening'")).firstMatch.tap() }
        step(app, "33 all time", wait: 3) { press(app, "All time") }
        app.terminate()
    }

    @MainActor func testBig() { use() }
    @MainActor func testSmall() { isSmall = true; use() }
    /// The parts of a launch and a backup, timed by the app itself.
    @MainActor func testBackup() {
        var app = launch("make", wait: true); sleep(3); app.terminate(); sleep(1)
        app = launch("backup", wait: true); app.terminate()
    }
}
