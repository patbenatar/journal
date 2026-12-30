import XCTest

/// The main screens at every size the app runs at, for review: CI runs this
/// class on an iPhone Duo (unfolded), iPads and an iPhone on its side (see
/// the `layouts` job in .github/workflows/ios.yml). Each screenshot's name
/// starts with the device and orientation.
final class LayoutTests: JournalUITestCase {
    private var landscape: Bool { ProcessInfo.processInfo.environment["LAYOUT_LANDSCAPE"] == "1" }

    private var device: String {
        let name = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? "device"
        return name.lowercased().replacingOccurrences(of: " ", with: "-") + (landscape ? "-landscape" : "")
    }

    override func setUp() {
        super.setUp()
        // Check every state, not just up to the first that drifts.
        continueAfterFailure = true
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
    }

    /// A sideways swipe must leave the page where it is: it only scrolls up
    /// and down, whatever the safe areas at its sides. Only a screen at the
    /// root takes a swipe to the right: anywhere else that's the way back.
    /// Swipes `handle` (something that isn't a button: a quick swipe on one
    /// can count as a tap) and watches `anchor`.
    private func assertNoSidewaysScroll(_ app: XCUIApplication, _ anchor: XCUIElement, handle: XCUIElement? = nil, root: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
        let handle = handle ?? anchor
        let before = anchor.frame.minX
        handle.swipeLeft()
        sleep(1)
        XCTAssertEqual(anchor.frame.minX, before, accuracy: 1, "a sideways swipe moved the page", file: file, line: line)
        guard root else { return }
        handle.swipeRight()
        sleep(1)
        XCTAssertEqual(anchor.frame.minX, before, accuracy: 1, "a sideways swipe moved the page", file: file, line: line)
    }

    private func shot(_ name: String) {
        sleep(1)
        snap("layout-\(device)-\(name)")
    }

    func testTheDay() {
        let app = waitForToday(launch())
        shot("1-today")
        assertNoSidewaysScroll(app, el(app, "day-title"))

        app.buttons["toggle-view"].tap()
        shot("2-every-card-open")
        assertNoSidewaysScroll(app, el(app, "day-title"))
        // Scrolled down, the page runs up under the status area: the date
        // never rides in a bar (and on the Duo there's no strip at all).
        el(app, "day-page").swipeUp(velocity: .slow)
        shot("2-every-card-open-scrolled")
        XCTAssertEqual(app.navigationBars.staticTexts.count, 0, "something appeared in the bar across the top")
        XCTAssertTrue(app.buttons["toggle-view"].isHittable)
        el(app, "day-page").swipeDown(velocity: .fast)
        el(app, "day-page").swipeDown(velocity: .fast)
        app.buttons["toggle-view"].tap()

        let line = el(app, "day-line")
        if line.waitForExistence(timeout: 5) {
            line.tap()
            shot("3-finished-renewals")
            line.tap()
        }

        let card = app.buttons["stacked-prompt-3"]
        if card.waitForExistence(timeout: 5) {
            card.tap()
            dismissKeyboardTip(app)
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15))
            el(app, "response-3").typeText("Writing with the keyboard up.")
            shot("4-writing")
            assertNoSidewaysScroll(app, el(app, "prompt-card-3"))
        }
    }

    /// Turning the device (on the Duo, the bar moves between a side column
    /// and the top) must leave the page square in the screen, not shifted
    /// sideways by what the side used to take up.
    func testTurningTheDevice() {
        let app = waitForToday(launch())
        let title = el(app, "day-title")
        for turn in [!landscape, landscape] {
            XCUIDevice.shared.orientation = turn ? .landscapeLeft : .portrait
            sleep(2)
            shot("9-turned-\(turn ? "landscape" : "portrait")")
            let window = app.windows.firstMatch.frame
            XCTAssertGreaterThanOrEqual(title.frame.minX, window.minX, "the page is shifted off the left edge")
            XCTAssertLessThanOrEqual(title.frame.maxX, window.maxX, "the page is shifted off the right edge")
            assertNoSidewaysScroll(app, title)
        }
    }

    func testTheDayAtNight() {
        waitForToday(launch(dark: true, hour: 22))
        shot("5-today-night")
    }

    func testPastDays() {
        let app = launch(["-ui-route", "past"])
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'past-day-'")).firstMatch.waitForExistence(timeout: 10))
        shot("6-past-days")
        assertNoSidewaysScroll(app, app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'past-day-'")).firstMatch, handle: el(app, "past-month"), root: false)
    }

    func testSettings() {
        let app = launch(["-ui-route", "settings"])
        XCTAssertTrue(el(app, "template-11").waitForExistence(timeout: 10))
        shot("7-settings")
        // Swiped on a header: a swipe on a row is its own, showing Delete.
        assertNoSidewaysScroll(app, el(app, "template-11"), handle: app.staticTexts["Questions for every day"], root: false)
    }

    func testARenewalsMessage() {
        let app = waitForToday(launch())
        let open = app.buttons["renewal-open-43"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        let message = el(app, "renewal-message")
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        shot("5-renewal-message")
        assertNoSidewaysScroll(app, message, root: false)
    }

    func testSignIn() {
        let app = launch(["-signed-out"])
        XCTAssertTrue(app.textFields["email"].waitForExistence(timeout: 10))
        shot("8-sign-in")
    }
}
