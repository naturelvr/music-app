import XCTest

/// 0.51.0 in the simulator: the statistics with a made-up history.
final class StatsTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    @MainActor private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    private func note(_ s: String) { print("RESULT \(Date().formatted(date: .omitted, time: .standard)) \(s)") }
    @MainActor private func at(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }
    @MainActor private func button(_ app: XCUIApplication, _ word: String, _ number: Int = 0) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", word)).element(boundBy: number)
    }
    @MainActor private func back(_ app: XCUIApplication) { at(app, 38, 84).tap(); sleep(1) }
    @MainActor private func up(_ app: XCUIApplication) { at(app, 200, 650).press(forDuration: 0.05, thenDragTo: at(app, 200, 130), withVelocity: .slow, thenHoldForDuration: 0.3); sleep(2) }
    /// Scrolls until it can be tapped.
    @MainActor private func find(_ app: XCUIApplication, _ element: XCUIElement) -> Bool {
        for _ in 0..<9 {
            if element.exists, element.frame.midY > 130, element.frame.midY < 700 { return true }
            up(app)
        }
        note("not found: \(element)")
        return false
    }

    @MainActor func testStats() {
        let app = XCUIApplication()
        app.launchEnvironment = ["QUEUE_TEST": "stats", "SONG": "1", "STATS": "1"]
        app.launchArguments = ["-AppleLocale", "en_GB"]
        let ready = XCTDarwinNotificationExpectation(notificationName: "vela.stats")
        app.launch()
        XCTAssert(app.buttons["Play"].firstMatch.waitForExistence(timeout: 30))
        note("ready: \(XCTWaiter().wait(for: [ready], timeout: 120) == .completed)")
        app.buttons["Library"].firstMatch.tap(); sleep(1)
        app.descendants(matching: .any)["Profile"].firstMatch.tap(); sleep(2); shot(app, "00 settings")
        button(app, "Your listening").tap(); sleep(4); shot(app, "01 four weeks")
        for (n, name) in ["6 months", "Year", "All time"].enumerated() {
            app.buttons[name].firstMatch.tap(); sleep(3); shot(app, "02 \(n) \(name)")
        }
        app.buttons["Year"].firstMatch.tap(); sleep(1)
        for i in 1...5 { up(app); shot(app, "03 year \(i)") }

        // A year and its picture.
        let year = button(app, "Your 2026")
        if find(app, year) {
            year.tap(); sleep(6); shot(app, "04 year page")
            let share = app.buttons["Share as a picture"].firstMatch
            if find(app, share) {
                shot(app, "05 year page end")
                note("share is on: \(share.isEnabled)")
                share.tap(); sleep(5); shot(app, "06 share sheet")
                at(app, 200, 90).tap(); sleep(2)
                if app.buttons["Close"].firstMatch.exists { app.buttons["Close"].firstMatch.tap(); sleep(1) }
            }
            shot(app, "07 after sharing"); back(app)
        }
        app.terminate()
    }

    /// The page's wide Play button, not the mini player's.
    @MainActor private func playFromPage(_ app: XCUIApplication, _ name: String) {
        guard let play = app.buttons.matching(identifier: "Play").allElementsBoundByIndex.first(where: { $0.frame.width > 200 }) else {
            return note("no Play button on the page")
        }
        note("play: \(play.frame) \(play.isEnabled)")
        play.tap(); sleep(8); shot(app, name)
    }

    /// The lists and the pages of a song, an artist and an album.
    @MainActor func testStatsPages() {
        let app = XCUIApplication()
        app.launchEnvironment = ["QUEUE_TEST": "stats", "SONG": "1", "STATS": "1"]
        app.launchArguments = ["-AppleLocale", "en_GB"]
        let ready = XCTDarwinNotificationExpectation(notificationName: "vela.stats")
        app.launch()
        XCTAssert(app.buttons["Play"].firstMatch.waitForExistence(timeout: 30))
        note("ready: \(XCTWaiter().wait(for: [ready], timeout: 120) == .completed)")
        app.buttons["Library"].firstMatch.tap(); sleep(1)
        app.descendants(matching: .any)["Profile"].firstMatch.tap(); sleep(2)
        button(app, "Your listening").tap(); sleep(2)
        app.buttons["Year"].firstMatch.tap(); sleep(3)

        // Songs, artists, albums: "Show all", minutes, the first row's page.
        for (n, title) in ["Top songs", "Top artists", "Top albums"].enumerated() {
            let head = app.staticTexts[title].firstMatch
            guard find(app, head) else { continue }
            at(app, 365, head.frame.midY).tap(); sleep(5); shot(app, "1\(n) a \(title)")
            app.buttons["Minutes"].firstMatch.tap(); sleep(1); shot(app, "1\(n) b in minutes")
            at(app, 200, 205).tap(); sleep(6); shot(app, "1\(n) c first one's page")
            if n == 0 { playFromPage(app, "10 cc song plays") }
            up(app); shot(app, "1\(n) d further down")
            if n == 1 {
                let all = app.buttons["Show all"].firstMatch
                if all.exists { all.tap(); sleep(3); shot(app, "11 e all songs of the artist"); back(app) }
                let open = button(app, "Open artist")
                if find(app, open) { open.tap(); sleep(6); shot(app, "11 f the artist"); back(app) }
            }
            if n == 2 {
                at(app, 200, 300).press(forDuration: 0.05, thenDragTo: at(app, 200, 700)); sleep(1)
                playFromPage(app, "12 e album plays")
            }
            back(app); back(app)
        }

        // Its own dates.
        for _ in 0..<4 { at(app, 200, 250).press(forDuration: 0.05, thenDragTo: at(app, 200, 700)); usleep(500_000) }
        app.buttons["Your own dates"].firstMatch.tap(); sleep(2); shot(app, "20 own dates")
        let picker = app.datePickers.firstMatch
        note("pickers: \(app.datePickers.count) \(picker.exists ? "\(picker.frame)" : "")")
        if picker.exists { at(app, 300, picker.frame.midY).tap(); sleep(2); shot(app, "21 a calendar"); at(app, 200, 100).tap(); sleep(1); shot(app, "21 b calendar closed") }
        if !app.buttons["Show"].firstMatch.exists { app.buttons["Your own dates"].firstMatch.tap(); sleep(2) }
        app.buttons["Show"].firstMatch.tap(); sleep(3); shot(app, "22 own dates shown")
        app.buttons["All time"].firstMatch.tap(); sleep(2)
        for title in ["New artists", "Skipped most"] {
            let row = button(app, title)
            app.buttons["6 months"].firstMatch.tap(); sleep(1)
            if find(app, row) { row.tap(); sleep(4); shot(app, "23 \(title)"); back(app) }
            for _ in 0..<5 { at(app, 200, 250).press(forDuration: 0.05, thenDragTo: at(app, 200, 700)); usleep(400_000) }
        }
        app.terminate()
    }
}
