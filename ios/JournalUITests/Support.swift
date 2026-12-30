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

    /// Types into `field` once it has the cursor. A field that takes focus
    /// by itself (an opened card, an empty message) can raise the keyboard
    /// a moment before it holds the cursor, or lose it to a scroll, and
    /// typing then fails; if the cursor hasn't arrived, tap the field.
    func type(_ text: String, into field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        if !waitForCursor(in: field, timeout: 2) {
            field.tap()
            XCTAssertTrue(waitForCursor(in: field, timeout: 5), "\(field) never took the cursor", file: file, line: line)
        }
        field.typeText(text)
    }

    /// Whether `field`, or a view inside it (a multi-line field's cursor
    /// lives in one), holds the cursor within `timeout`.
    private func waitForCursor(in field: XCUIElement, timeout: TimeInterval) -> Bool {
        let hasCursor = { (element: XCUIElement) in element.exists && (element.value(forKey: "hasKeyboardFocus") as? Bool) == true }
        let end = Date().addingTimeInterval(timeout)
        repeat {
            if hasCursor(field) || hasCursor(field.textViews.firstMatch) || hasCursor(field.textFields.firstMatch) { return true }
            usleep(200_000)
        } while Date() < end
        return false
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

    /// Waits until `element` has stopped moving (a sheet rising, a card
    /// gliding), so a tap lands where it is.
    func waitForStill(_ element: XCUIElement, timeout: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), file: file, line: line)
        let end = Date().addingTimeInterval(timeout)
        var last = element.frame
        while Date() < end {
            usleep(300_000)
            let now = element.frame
            if now == last && element.isHittable { return }
            last = now
        }
        XCTFail("\(element) kept moving", file: file, line: line)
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
