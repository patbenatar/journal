import XCTest

/// The app works offline: pages and Settings open from what's kept on the
/// device, writing is kept there (across the app being closed) and sent once
/// the server can be reached. `-ui-offline` makes every request fail as with
/// no signal; `-ui-keep-store` keeps what the last launch kept.
final class OfflineTests: JournalUITestCase {
    /// The first element whose `field` (label, value, identifier) matches.
    private func any(_ app: XCUIApplication, _ field: String, _ op: String, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "\(field) \(op) %@", text)).firstMatch
    }

    /// Nothing waiting to be sent.
    private func waitForSynced(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let pending = el(app, "sync-pending")
        let synced = expectation(for: NSPredicate(format: "label == '0'"), evaluatedWith: pending)
        XCTAssertEqual(XCTWaiter().wait(for: [synced], timeout: 20), .completed, "everything reached the server", file: file, line: line)
    }

    /// Opens online once, so today's page and Settings are kept on the device.
    private func openOnlineOnce() {
        let app = waitForToday(launch())
        sleep(2)
        app.terminate()
    }

    func testWritingOfflineIsKeptAndSentLater() {
        openOnlineOnce()

        // No signal: the page opens as it was, says it's offline, and takes writing.
        var app = waitForToday(launch(["-ui-offline", "-ui-keep-store"]))
        XCTAssertTrue(el(app, "offline").waitForExistence(timeout: 10), "it says it's offline")
        app.buttons["stacked-prompt-3"].tap()
        let response = el(app, "response-3")
        XCTAssertTrue(response.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15))
        dismissKeyboardTip(app)
        type("Written with no signal.", into: response)
        XCTAssertTrue(waitForValue(response, "Written with no signal."))
        snap("offline-writing")
        sleep(1)
        app.terminate()

        // Closed and opened again, still offline: it's still there, waiting.
        app = waitForToday(launch(["-ui-offline", "-ui-keep-store"]))
        app.buttons["stacked-prompt-3"].tap()
        XCTAssertTrue(waitForValue(el(app, "response-3"), "Written with no signal."), "kept on the device")
        XCTAssertNotEqual(el(app, "sync-pending").label, "0", "and still to be sent")
        app.terminate()

        // Back online: it's sent, and stays.
        app = waitForToday(launch(["-ui-keep-store"]))
        waitForSynced(app)
        XCTAssertFalse(el(app, "offline").exists)
        app.buttons["stacked-prompt-3"].tap()
        XCTAssertTrue(waitForValue(el(app, "response-3"), "Written with no signal."))
    }

    func testANewDayOfflineIsLaidOutFromSettings() {
        openOnlineOnce()

        // A new day with no signal: the page is laid out from Settings kept on the device.
        var app = waitForToday(launch(["-ui-offline", "-ui-keep-store", "-ui-forget-today"]))
        XCTAssertTrue(el(app, "offline").waitForExistence(timeout: 10))
        XCTAssertTrue(any(app, "label", "CONTAINS", "What am I avoiding today?").waitForExistence(timeout: 5), "the everyday questions are there")
        XCTAssertTrue(any(app, "label", "CONTAINS", "comes when you're back online").exists, "the fresh one waits for the server")
        let field = any(app, "identifier", "BEGINSWITH", "response-")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let id = field.identifier
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15))
        dismissKeyboardTip(app)
        field.typeText("Tired but here.")
        snap("offline-new-day")
        sleep(1)
        app.terminate()

        // Online: the page is matched to the server's. Nothing written is
        // lost, even where the server's page already had an answer.
        app = waitForToday(launch(["-ui-keep-store"]))
        waitForSynced(app)
        // It's answered now, so the page opens on the next question.
        let card = app.buttons["stacked-prompt-" + id.dropFirst("response-".count)]
        if card.waitForExistence(timeout: 3) { card.tap() }
        let answer = el(app, id)
        let both = expectation(for: NSPredicate(format: "value CONTAINS 'Tired but here.' AND value CONTAINS 'Rested, for once.'"), evaluatedWith: answer)
        XCTAssertEqual(XCTWaiter().wait(for: [both], timeout: 10), .completed, "both answers are kept")
        XCTAssertFalse(any(app, "label", "CONTAINS", "comes when you're back online").exists, "the fresh question arrived")
        snap("offline-new-day-synced")
    }

    func testSettingsChangeOffline() {
        openOnlineOnce()

        var app = launch(["-ui-offline", "-ui-keep-store", "-ui-route", "settings"])
        XCTAssertTrue(el(app, "template-11").waitForExistence(timeout: 10), "Settings open from what's kept")
        app.buttons["add-fixed"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15), "a question added offline takes the cursor")
        dismissKeyboardTip(app)
        app.typeText("What did I learn today?")
        XCTAssertTrue(any(app, "value", "==", "What did I learn today?").waitForExistence(timeout: 5))
        snap("offline-settings")
        sleep(1)
        app.terminate()

        app = launch(["-ui-keep-store", "-ui-route", "settings"])
        XCTAssertTrue(el(app, "template-11").waitForExistence(timeout: 10))
        waitForSynced(app)
        XCTAssertTrue(any(app, "label", "CONTAINS", "What did I learn today?").waitForExistence(timeout: 5), "it reached the server, and stays")
    }
}
