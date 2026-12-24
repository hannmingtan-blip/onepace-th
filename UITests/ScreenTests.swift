import XCTest

/// Walks through the app, plays a real episode, and saves screenshots to
/// $SHOTS on the Mac. Run by test.sh.
final class ScreenTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
    }

    private func shot(_ name: String) {
        let image = XCUIScreen.main.screenshot()
        guard let folder = ProcessInfo.processInfo.environment["SHOTS"] else { return }
        try? image.pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    }

    /// Every button must be fully on screen.
    private func checkFits(_ where_: String) {
        let screen = app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1)
        for button in app.buttons.allElementsBoundByIndex where button.exists && button.isHittable {
            XCTAssertTrue(screen.contains(button.frame), "\(where_): \(button.label) \(button.frame) outside \(screen)")
        }
    }

    func testBrowse() {
        app.launchArguments = ["-opth-lang", "th"]
        app.launch()
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 20))
        sleep(6)
        shot("1-home")
        app.swipeUp()
        sleep(4)
        shot("2-home-shelves")
        app.swipeDown()
        app.buttons["all-episodes"].tap()
        sleep(5)
        shot("3-arc")
        app.swipeUp()
        sleep(3)
        shot("4-arc-episodes")
        app.tabBars.buttons.element(boundBy: 1).tap()
        sleep(1)
        shot("5-downloads")
        app.tabBars.buttons.element(boundBy: 2).tap()
        sleep(4)
        shot("6-search")
        app.tabBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        if app.buttons["settings"].waitForExistence(timeout: 5) { app.buttons["settings"].tap() }
        sleep(1)
        shot("7-settings")
    }

    func testPlayer() {
        app.launchArguments = ["-opth-lang", "th", "-opth-last", "wano|1", "-opth-progress",
                               "<dict><key>wano|1</key><real>0.1</real></dict>"]
        app.launch()
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 20))
        app.buttons["play"].tap()
        sleep(1)
        shot("p1-loading")
        checkFits("loading")
        let began = Date()
        let position = app.descendants(matching: .any)["position"]
        let playPause = app.buttons["play-pause"]
        while Date().timeIntervalSince(began) < 90, !playPause.exists,
              app.descendants(matching: .any)["loading"].exists { usleep(300_000) }
        print("STARTUP SECONDS \(Date().timeIntervalSince(began))")
        sleep(5)
        shot("p2-playing")
        showControls()
        shot("p3-portrait")
        checkFits("portrait")
        let first = position.value as? String ?? "none"
        sleep(4)
        showControls()
        let second = position.value as? String ?? "none"
        print("POSITION \(first) -> \(second)")
        XCTAssertNotEqual(first, second, "video is not moving")
        XCTAssertNotEqual(second, "0:00")
        XCTAssertFalse(second.hasPrefix("0:"), "did not resume: \(second)")

        showControls()
        app.buttons["rotate"].tap()
        sleep(3)
        showControls()
        shot("p4-landscape")
        checkFits("landscape")
        showControls()
        app.buttons["tracks"].tap()
        sleep(1)
        shot("p5-tracks")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)).tap()
        sleep(6)
        shot("p6-subtitles")
        sleep(5)
        shot("p7-subtitles")
        showControls()
        app.buttons["close"].tap()
        sleep(2)
        shot("p8-closed")
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 5))
    }

    private func showControls() {
        if app.buttons["close"].exists { return }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        _ = app.buttons["close"].waitForExistence(timeout: 3)
    }
}
