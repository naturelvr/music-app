import XCTest

/// 0.47.0 in the simulator: the three looks, the settings, and the DJ from song to song.
final class PlayerTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    @MainActor private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    private func note(_ s: String) { print("RESULT \(Date().formatted(date: .omitted, time: .standard)) \(s)") }
    @MainActor private func at(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }
    @MainActor private func start(_ name: String, song: Int = 1, look: String? = nil, style: String = "soft", moving: Bool = true,
                                  env: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment = ["QUEUE_TEST": name, "SONG": "\(song)"].merging(env) { $1 }
        if let look { app.launchArguments = ["-player.look", look, "-covers.movingStyle", style, "-covers.moving", moving ? "YES" : "NO"] }
        app.launch()
        return app
    }
    @MainActor private func openPlayer(_ app: XCUIApplication, play: Bool = true) {
        XCTAssert(app.buttons["Play"].firstMatch.waitForExistence(timeout: 30), app.debugDescription)
        sleep(1); at(app, 150, 765).tap()
        XCTAssert(app.buttons["Queue"].firstMatch.waitForExistence(timeout: 15), app.debugDescription)
        if play { app.buttons["Play"].firstMatch.tap() }
    }

    /// Waits for the mix to begin, without looking at the screen; it is 8 s long.
    @MainActor private func waitForMix(_ timeout: TimeInterval = 70) {
        let mix = XCTDarwinNotificationExpectation(notificationName: "vela.mix")
        let began = Date()
        note("mix began: \(XCTWaiter.wait(for: [mix], timeout: timeout) == .completed) after \(Int(Date().timeIntervalSince(began))) s")
    }
    private static let mix = ["CROSSFADE": "1", "LENGTH": "8", "POSITION": "55"]

    /// Glass, from song 1 into 2, watched to the end.
    @MainActor func testMix() {
        let app = start("mix", look: "glass", env: Self.mix)
        openPlayer(app); sleep(3); shot(app, "0 before")
        waitForMix()
        for i in 1...10 { shot(app, "1 mix \(i)"); usleep(700_000) }
        app.terminate()
    }

    /// The queue during a mix.
    @MainActor func testQueue() {
        let app = start("queue", look: "glass", env: Self.mix)
        openPlayer(app); app.buttons["Queue"].firstMatch.tap(); sleep(2); shot(app, "0 queue before")
        waitForMix()
        for i in 1...8 { shot(app, "1 queue \(i)"); usleep(900_000) }
        app.terminate()
    }

    /// Colour, lyrics open. Also the change from line to line; a tap below the last line brings the controls.
    @MainActor func testLyrics() {
        let app = start("lyrics", look: "colour", env: Self.mix)
        openPlayer(app); sleep(2); app.buttons["Lyrics"].firstMatch.tap(); sleep(2); shot(app, "0 lyrics")
        waitForMix(); at(app, 200, 560).tap()
        for i in 1...8 { shot(app, "1 lyrics \(i)"); usleep(800_000) }
        app.terminate()
    }

    /// Next in a mix: the new song at once, and not the one after it.
    @MainActor func testNext() {
        let app = start("next", look: "full", style: "vivid", env: Self.mix)
        openPlayer(app); waitForMix(); sleep(1)
        at(app, 310, 738).tap()
        for i in 1...4 { shot(app, "1 next \(i)"); usleep(300_000) }
        sleep(2); shot(app, "2 next later")
        note("new song: \(app.staticTexts["Blinding Lights"].firstMatch.exists)")
        app.terminate()
    }

    /// Back in the old song by the progress bar, then its mix again and Pause in it.
    @MainActor func testBack() {
        let app = start("back", look: "glass", env: Self.mix)
        openPlayer(app); waitForMix()
        at(app, 330, 657).press(forDuration: 0.1, thenDragTo: at(app, 240, 657))
        for i in 1...4 { shot(app, "0 dragged \(i)"); usleep(500_000) }
        note("old song goes on: \(app.staticTexts["Kill Bill"].firstMatch.exists)")
        waitForMix(); at(app, 201, 738).tap(); sleep(1); shot(app, "1 paused")
        at(app, 201, 738).tap(); sleep(2); shot(app, "2 goes on"); app.terminate()
    }

    /// Previous in a mix: the old song from its start.
    @MainActor func testPrevious() {
        let app = start("previous", look: "glass", env: Self.mix)
        openPlayer(app); waitForMix(); at(app, 93, 738).tap()
        for i in 1...4 { shot(app, "1 previous \(i)"); usleep(500_000) }
        note("old song again: \(app.staticTexts["Kill Bill"].firstMatch.exists)"); app.terminate()
    }

    /// 0.57.0's twitch at a line change: the same song drawn in four ways.
    @MainActor private func watch(_ lyrics: String, _ way: Int) {
        let app = start("lyrics\(way)", look: "glass", moving: false, env: ["LYRICS": lyrics, "WAY": "\(way)"])
        XCTAssert(app.buttons["Play"].firstMatch.waitForExistence(timeout: 60))
        sleep(5); shot(app, "0 home")
        for _ in 0..<3 where !app.buttons["Lyrics"].firstMatch.exists { at(app, 150, 765).tap(); sleep(3) }
        shot(app, "1 player"); app.buttons["Lyrics"].firstMatch.tap(); sleep(2); shot(app, "2 lyrics")
        at(app, 201, 738).tap(); sleep(3); shot(app, "3 plays"); sleep(78)
        app.terminate()
    }
    @MainActor func testWord0() { watch("word", 0) }
    @MainActor func testWord1() { watch("word", 1) }
    @MainActor func testWord2() { watch("word", 2) }
    @MainActor func testWord3() { watch("word", 3) }
    @MainActor func testLine0() { watch("line", 0) }

    @MainActor func testSources() {
        let app = start("sources", env: ["SOURCES": "1"])
        XCTAssert(app.buttons["Play"].firstMatch.waitForExistence(timeout: 30)); sleep(45)
        app.terminate()
    }

    /// 0.49.0: two songs that don't fit together only fade; it still says "Mixing".
    @MainActor func testFade() {
        let app = start("fade", song: 3, look: "glass", env: Self.mix)
        openPlayer(app); sleep(2); shot(app, "0 before")
        waitForMix()
        for i in 1...10 { shot(app, "1 fade \(i)"); usleep(700_000) }
        app.terminate()
    }

    /// 0.50.0: songs chosen for a made-up taste; the app does it by itself and writes it down.
    @MainActor func testAutoplay() {
        let app = start("autoplay", env: ["AUTOPLAY": "1"])
        XCTAssert(app.buttons["Play"].firstMatch.waitForExistence(timeout: 30)); sleep(35)
        at(app, 150, 765).tap(); sleep(3); app.buttons["Queue"].firstMatch.tap(); sleep(3); shot(app, "0 queue")
        sleep(125); shot(app, "1 queue after the video"); sleep(75); shot(app, "2 after skipping"); app.terminate()
    }
}
