import XCTest

/// 0.49.0 in the simulator: Import music with real public playlists and a made-up export.
final class ImportTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    @MainActor private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    private func note(_ s: String) { print("RESULT \(Date().formatted(date: .omitted, time: .standard)) \(s)") }
    @MainActor private func at(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }
    @MainActor private func start(_ name: String, env: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment = ["QUEUE_TEST": name, "SONG": "1"].merging(env) { $1 }
        app.launch()
        XCTAssert(app.buttons["Play"].firstMatch.waitForExistence(timeout: 30))
        return app
    }
    /// A button whose label contains one of the words.
    @MainActor private func button(_ app: XCUIApplication, _ words: String...) -> XCUIElement {
        app.buttons.matching(NSCompoundPredicate(orPredicateWithSubpredicates: words.map { NSPredicate(format: "label CONTAINS %@", $0) })).firstMatch
    }
    @MainActor private func openSettings(_ app: XCUIApplication) {
        app.buttons["Library"].firstMatch.tap(); sleep(1)
        app.descendants(matching: .any)["Profile"].firstMatch.tap(); sleep(2)
    }
    @MainActor private func openImport(_ app: XCUIApplication) {
        openSettings(app); shot(app, "0 settings")
        button(app, "Import music").tap(); sleep(2); shot(app, "1 import music")
    }
    @MainActor private func type(_ app: XCUIApplication, _ link: String) {
        app.textFields.firstMatch.tap(); sleep(1)
        app.textFields.firstMatch.typeText(link + "\n")
    }
    /// Tapped, as a person does; iOS asks, because the link was copied outside of Vela.
    @MainActor private func paste(_ app: XCUIApplication, _ link: String) {
        let button = app.buttons["Paste"].firstMatch
        note("Paste button: \(button.waitForExistence(timeout: 5)) \(button.exists ? "\(button.frame), on \(button.isEnabled)" : "")")
        if button.exists { button.tap() }
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = board.buttons["Allow Paste"].firstMatch
        note("iOS asks: \(allow.waitForExistence(timeout: 6))")
        if allow.exists { shot(app, "iOS asks"); allow.tap() }
        else { note("buttons outside: \(board.buttons.allElementsBoundByIndex.prefix(12).map(\.label)), alerts \(board.alerts.count) and \(app.alerts.count)"); shot(app, "no question") }
        let worked = began(app)
        note("Paste worked: \(worked)")
        if !worked { shot(app, "paste didn't work"); type(app, link) }
    }
    @MainActor private func began(_ app: XCUIApplication) -> Bool {
        app.staticTexts["Finding songs"].firstMatch.waitForExistence(timeout: 8) || app.staticTexts["found"].firstMatch.exists
    }
    /// The page of an import that isn't added yet: open already, or under Not finished.
    @MainActor private func openLeft(_ app: XCUIApplication) {
        let row = button(app, "to add")
        for _ in 0..<60 {
            if app.staticTexts["found"].firstMatch.exists { return }
            if row.exists { row.tap(); sleep(2); return }
            sleep(2)
        }
        note("no import to open")
    }
    @MainActor private func back(_ app: XCUIApplication) { at(app, 38, 84).tap(); sleep(1) }
    @MainActor private func waitForAdd(_ app: XCUIApplication, _ timeout: TimeInterval) -> XCUIElement {
        let add = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add '")).firstMatch
        let began = Date()
        note("the list came: \(add.waitForExistence(timeout: timeout)) after \(Int(Date().timeIntervalSince(began))) s, \(add.exists ? add.label : "-")")
        return add
    }

    /// Thirty public playlists, read by the app itself (in the log).
    @MainActor func testLinks() {
        let app = start("links", env: ["LINKS": "1"]); sleep(75); app.terminate()
    }

    /// A Spotify playlist by link: finding, the list, choosing, listening while music plays, adding.
    @MainActor func testLink() {
        let app = start("link"); openImport(app)
        type(app, "open.spotify.com/playlist/0000000000000000000000"); sleep(6); shot(app, "2 bad link")
        app.buttons["Clear link"].firstMatch.tap(); sleep(1); shot(app, "3 cleared")
        paste(app, "https://open.spotify.com/playlist/6qI2GFUaf3GCeecJ3huGxB")
        shot(app, "4 finding"); sleep(2); shot(app, "4 finding later")
        back(app); shot(app, "5 import music while finding"); back(app); shot(app, "6 settings while finding")
        button(app, "Import music").tap(); sleep(2); shot(app, "7 back in it"); openLeft(app)
        let add = waitForAdd(app, 240); sleep(2); shot(app, "8 the list")
        at(app, 350, 765).tap(); sleep(2); shot(app, "9 music plays")
        let doubt = button(app, "longer", "shorter", "version", "another artist", "Another title", "Uploaded video", "Music video")
        if doubt.waitForExistence(timeout: 5) {
            doubt.tap(); sleep(2); shot(app, "10 which one")
            app.buttons["Listen"].firstMatch.tap(); sleep(1); shot(app, "11 listening starts"); sleep(12); shot(app, "12 listening")
            app.buttons["None of these"].firstMatch.tap(); sleep(3); shot(app, "13 none of these")
            if doubt.exists { doubt.tap(); sleep(2); at(app, 200, 874 - 474 + 88 + 32).tap(); sleep(2); shot(app, "14 picked") }
        }
        app.swipeUp(); sleep(1); shot(app, "15 list lower"); app.swipeDown(); app.swipeDown(); sleep(1)
        if add.exists { add.tap() }
        sleep(2); shot(app, "16 added")
        app.buttons["Open playlist"].firstMatch.tap(); sleep(3); shot(app, "17 the playlist")
        app.terminate()
    }

    /// Everything from a file; closed in the middle.
    @MainActor func testFile() {
        let app = start("file"); openImport(app)
        app.buttons["Spotify, Beta"].firstMatch.tap(); sleep(2); shot(app, "2 guide Spotify"); back(app)
        button(app, "Apple Music").tap(); sleep(2); shot(app, "2 guide Apple"); back(app)
        button(app, "YouTube Music").tap(); sleep(2); shot(app, "2 guide YouTube"); back(app)
        button(app, "Choose a file").tap(); sleep(3); shot(app, "3 in your file")
        button(app, "Playlists").tap(); sleep(2); shot(app, "4 playlists")
        button(app, "Party").tap(); sleep(1); shot(app, "5 without Party"); back(app); shot(app, "6 in your file")
        app.buttons["Continue"].firstMatch.tap(); sleep(1); shot(app, "7 finding"); sleep(3); shot(app, "7 finding later")
        XCUIDevice.shared.press(.home); sleep(1); app.terminate(); sleep(1); app.launchEnvironment["KEEP"] = "1"; app.launch(); sleep(4)
        openSettings(app); shot(app, "8 settings after closing")
        button(app, "Import music").tap(); sleep(3); shot(app, "9 goes on")
        // Still finding: its page opens by itself. Ready: it is under Not finished.
        openLeft(app)
        let add = waitForAdd(app, 120); sleep(2); shot(app, "10 the list")
        app.swipeUp(); sleep(1); shot(app, "11 list lower"); app.swipeDown(); sleep(1)
        if add.exists { add.tap() }
        sleep(3); shot(app, "12 added")
        app.buttons["Open library"].firstMatch.tap(); sleep(3); shot(app, "13 library")
        openSettings(app); button(app, "Import music").tap(); sleep(3); app.swipeUp(); sleep(2); shot(app, "14 imported history")
        app.buttons["Remove"].firstMatch.tap(); sleep(2); shot(app, "15 remove?")
        app.alerts.buttons["Remove"].firstMatch.tap(); sleep(2); shot(app, "16 removed")
        app.terminate()
    }

    /// More than 100 songs by link, a YouTube list and Apple's.
    @MainActor func testLimit() {
        let app = start("limit"); openImport(app)
        type(app, "https://open.spotify.com/playlist/31j5XgIgxPeHeugNaDFw5W"); _ = waitForAdd(app, 240); sleep(2); shot(app, "2 cut list"); back(app)
        type(app, "https://music.youtube.com/playlist?list=PLSvWIm9Yll8I"); _ = waitForAdd(app, 60); sleep(2); shot(app, "3 YouTube"); back(app); shot(app, "4 not finished")
        type(app, "https://music.apple.com/ua/playlist/best-r-b-songs-of-the-80s-vol-1/pl.c25143468d0046d191523f40bb1e6667"); _ = waitForAdd(app, 120); sleep(2); shot(app, "5 Apple")
        app.terminate()
    }
}
