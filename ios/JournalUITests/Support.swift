import XCTest

/// Shared launching and screenshot helpers. Every test runs against canned
/// fixtures (-ui-testing), so no server is needed.
class JournalUITestCase: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Launches the app. `hour` pins the horizon's time of day so
    /// screenshots are stable. The sky holds still unless `drifting`: while
    /// it moves, XCUITest waits up to a minute for the app to settle after
    /// a menu or sheet opens over it.
    func launch(_ extra: [String] = [], dark: Bool = false, hour: Double = 9, fresh: Bool = true, drifting: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-ui-hour", String(hour)] + extra + (dark ? ["-ui-dark"] : []) + (drifting ? [] : ["-ui-still-sky"])
        if fresh { app.launchArguments += ["-journal.dayView.showAll", "NO", "-journal.renewals.expanded", "NO"] }
        app.launch()
        return app
    }

    func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Any element by accessibility identifier, whatever its type.
    func el(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @discardableResult
    func waitForToday(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> XCUIApplication {
        XCTAssertTrue(el(app, "day-title").waitForExistence(timeout: 15), "today's page didn't appear", file: file, line: line)
        XCTAssertTrue(el(app, "day-page").waitForExistence(timeout: 10), file: file, line: line)
        return app
    }

    /// The simulator's first keyboard shows a "slide to type" tip that
    /// covers the screen; wave it away.
    func dismissKeyboardTip(_ app: XCUIApplication) {
        let tip = app.buttons["Continue"]
        if tip.waitForExistence(timeout: 2) { tip.tap() }
    }

    /// Opens the app menu and picks `item`, without waiting a minute for the
    /// menu's animations to report done (see Quiescence).
    func openMenu(_ app: XCUIApplication, _ item: String) {
        let menu = app.buttons["app-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        Quiescence.skippingAnimations {
            menu.tap()
            let button = app.buttons[item]
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            button.tap()
        }
    }

    /// Waits for `element` to go away.
    func waitForGone(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
    }

    /// Waits for `element`'s accessibility value to become `value`.
    func waitForValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 8) -> Bool {
        let match = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: element)
        return XCTWaiter().wait(for: [match], timeout: timeout) == .completed
    }

    /// Scrolls until `element` is comfortably on screen.
    func reveal(_ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let screen = app.windows.firstMatch.frame
        var tries = 0
        while !(element.exists && element.isHittable && element.frame.maxY < screen.maxY - 120) && tries < 12 {
            app.swipeUp(velocity: .slow)
            tries += 1
        }
        XCTAssertTrue(element.exists && element.isHittable, "Couldn't reveal \(element)", file: file, line: line)
    }
}
