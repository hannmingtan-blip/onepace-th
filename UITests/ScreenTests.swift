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
        XCTAssertEqual(app.buttons["tracks"].value as? String, "ไทย · ญี่ปุ่น", "not Thai subtitles on Japanese audio")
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
        let english = app.buttons["อังกฤษ"].firstMatch
        setPlaying(true)
        // On a slow Mac the controls can fade before the tap arrives, which
        // then only brings them back: make sure the menu did open.
        for _ in 0..<4 where !english.exists {
            if label(of: "play-pause") == nil { centre.tap() }
            tracks.tap()
            _ = english.waitForExistence(timeout: 8)
        }
        XCTAssertTrue(english.exists, "menu did not open")
        sleep(30)
        shot("p5-tracks")
        XCTAssertTrue(english.exists, "menu closed by itself")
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

    /// The chosen English dub comes back with the next episode, still with Thai
    /// subtitles.
    func testDub() {
        app.launchArguments = ["-opth-lang", "th", "-opth-controls-seconds", "60", "-opth-last", "wano|1",
                               "-opth-audio", "eng"]
        app.launch()
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 20))
        app.buttons["play"].tap()
        XCTAssertTrue(app.buttons["play-pause"].waitForExistence(timeout: 90))
        sleep(5)
        setPlaying(false)
        XCTAssertEqual(app.buttons["tracks"].value as? String, "ไทย · อังกฤษ", "not Thai subtitles on the English dub")
        app.buttons["tracks"].tap()
        XCTAssertTrue(app.buttons["ญี่ปุ่น"].firstMatch.waitForExistence(timeout: 8), "no choice of audio")
        shot("d1-dub")
    }

    /// Only iPad simulators have picture in picture, and they show the small
    /// window black: the app counts the frames it drew subtitles into instead.
    func testPiP() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "no picture in picture here")
        app.launchArguments = ["-opth-lang", "th", "-opth-controls-seconds", "60", "-opth-last", "wano|1", "-opth-progress",
                               "<dict><key>wano|1</key><real>0.1</real></dict>"]
        app.launch()
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 20))
        app.buttons["play"].tap()
        XCTAssertTrue(app.buttons["play-pause"].waitForExistence(timeout: 90))
        sleep(5)
        shot("i1-playing")
        app.buttons["pip"].tap()
        sleep(4)
        XCUIDevice.shared.press(.home)
        // Long enough for a line of dialogue, also on a slow Mac.
        for i in 1...4 {
            sleep(10)
            shot("i2-pip-\(i)")
        }
        // iOS reports an app in picture in picture as in the foreground.
        XCTAssertNotEqual(app.state, .notRunning, "stopped in picture in picture")
        app.activate()
        sleep(4)
        for _ in 0..<4 where !app.buttons["settings"].isHittable {
            if label(of: "close") == nil { centre.tap() }
            if app.buttons["close"].waitForExistence(timeout: 5) { app.buttons["close"].tap() }
            sleep(3)
        }
        app.buttons["settings"].tap()
        let line = app.staticTexts["pip-report"]
        XCTAssertTrue(line.waitForExistence(timeout: 10), "no report")
        shot("i3-report")
        let report = line.label
        print("SUBTITLE \(report)")
        func count(_ name: String) -> Int {
            report.components(separatedBy: "\(name) ").last.flatMap { Int($0.prefix { $0.isNumber }) } ?? 0
        }
        XCTAssertGreaterThan(count("text"), 0, "no subtitles reached picture in picture: \(report)")
        XCTAssertEqual(count("text"), count("drawn"), "subtitles not drawn: \(report)")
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
