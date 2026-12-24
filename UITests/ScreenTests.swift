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

    /// Every button of the player must be fully on screen. Works on a
    /// snapshot, because the controls can fade away during the check.
    private func checkFits(_ where_: String) {
        guard let root = try? app.snapshot() else { return XCTFail("\(where_): no snapshot") }
        let screen = root.frame.insetBy(dx: -1, dy: -1)
        let controls = ["close", "rotate", "tracks", "more", "play-pause", "position"]
        var buttons = 0
        func visit(_ item: XCUIElementSnapshot) {
            if controls.contains(item.identifier), !item.frame.isEmpty {
                buttons += 1
                XCTAssertTrue(screen.contains(item.frame), "\(where_): \(item.label) \(item.frame) outside \(screen)")
            }
            item.children.forEach(visit)
        }
        visit(root)
        XCTAssertGreaterThan(buttons, 2, "\(where_): no controls found")
    }

    func testBrowse() {
        app.launchArguments = ["-opth-lang", "th"]
        app.launch()
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 20))
        sleep(6)
        shot("1-home")
        app.buttons["settings"].tap()
        sleep(2)
        shot("7-settings")
        app.navigationBars.buttons.allElementsBoundByIndex.last?.tap()
        sleep(1)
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
    }

    func testPlayer() {
        app.launchArguments = ["-opth-lang", "th", "-opth-controls-seconds", "25", "-opth-last", "wano|1", "-opth-progress",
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
        // Paused, the controls stay, however slow this Mac is.
        setPlaying(false)
        shot("p3-portrait")
        checkFits("portrait")
        print("SUBTITLE \(app.buttons["tracks"].value ?? "nil")")
        XCTAssertEqual(app.buttons["tracks"].value as? String, "ไทย", "Thai subtitles are not on")
        let first = position.value as? String ?? "none"
        setPlaying(true)
        sleep(4)
        setPlaying(false)
        let second = position.value as? String ?? "none"
        print("POSITION \(first) -> \(second)")
        XCTAssertNotEqual(first, second, "video is not moving")
        XCTAssertFalse(second.hasPrefix("0:"), "did not resume: \(second)")

        app.buttons["rotate"].tap()
        sleep(4)
        shot("p4-landscape")
        checkFits("landscape")
        // A menu must stay open while playing, after the controls have faded.
        let tracks = app.buttons["tracks"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        centre.tap()
        tracks.tap()
        sleep(30)
        shot("p5-tracks")
        XCTAssertTrue(app.buttons["อังกฤษ"].firstMatch.exists, "menu closed by itself")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)).tap()
        sleep(3)
        shot("p6-subtitles")
        sleep(5)
        shot("p7-subtitles")
        setPlaying(false)
        app.buttons["close"].tap()
        sleep(2)
        shot("p8-closed")
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 5))
    }

    func testPiP1Wano() { pip("wano", patched: true) }
    func testPiP2Marineford() { pip("marineford", patched: true) }
    func testPiP3NoPatch() { pip("wano", patched: false) }

    private func pip(_ arc: String, patched: Bool) {
        let name = arc + (patched ? "-cpu" : "-gpu")
        app.launchArguments = ["-opth-lang", "th", "-opth-controls-seconds", "60", "-opth-last", "\(arc)|1", "-opth-progress",
                               "<dict><key>\(arc)|1</key><real>0.3</real></dict>"]
        app.launchEnvironment["FRAMES"] = ProcessInfo.processInfo.environment["SHOTS"]! + "/frame-" + name
        if !patched { app.launchEnvironment["NOPATCH"] = "1" }
        app.launch()
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 20))
        app.buttons["play"].tap()
        XCTAssertTrue(app.buttons["play-pause"].waitForExistence(timeout: 90))
        sleep(5)
        app.buttons["pip"].tap()
        sleep(4)
        XCUIDevice.shared.press(.home)
        for i in 1...2 { sleep(12); shot("window-\(name)-\(i)") }
        app.terminate()
    }

    /// Read from a snapshot, so a button that just faded is not an error.
    private func label(of identifier: String) -> String? {
        func find(_ item: XCUIElementSnapshot) -> String? {
            if item.identifier == identifier { return item.label }
            for child in item.children { if let found = find(child) { return found } }
            return nil
        }
        return (try? app.snapshot()).flatMap(find)
    }

    private var centre: XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) }

    /// The centre is the play button when the controls are up, and brings them
    /// up when they are not.
    private func setPlaying(_ playing: Bool) {
        for _ in 0..<8 {
            if label(of: "play-pause") == (playing ? "หยุดชั่วคราว" : "เล่น") { return }
            centre.tap()
            sleep(2)
        }
        XCTFail("could not \(playing ? "play" : "pause")")
    }
}
