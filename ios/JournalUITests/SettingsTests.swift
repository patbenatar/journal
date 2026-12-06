import XCTest

final class SettingsTests: JournalUITestCase {
    private func openSettings(_ extra: [String] = [], dark: Bool = false) -> XCUIApplication {
        let app = launch(["-ui-route", "settings"] + extra, dark: dark)
        XCTAssertTrue(el(app, "template-11").waitForExistence(timeout: 10))
        return app
    }

    func testSettingsLightAndDark() {
        let app = openSettings()
        snap("settings-top")
        reveal(app.buttons["sign-out"], in: app)
        snap("settings-bottom")
        app.terminate()
        _ = openSettings(dark: true)
        snap("settings-dark")
    }

    func testAddingADailyQuestion() {
        let app = openSettings()
        app.buttons["add-fixed"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "a new question takes the cursor")
        dismissKeyboardTip(app)
        app.typeText("What did I learn today?")
        XCTAssertTrue(el(app, "save-saved").waitForExistence(timeout: 5))
    }

    func testChoosingChatGPTShowsSetup() {
        let app = openSettings()
        reveal(app.buttons["source-chatgpt"], in: app)
        app.buttons["source-chatgpt"].tap()
        let setup = el(app, "chatgpt-setup")
        XCTAssertTrue(setup.waitForExistence(timeout: 5))
        XCTAssertTrue(el(app, "not-connected").exists)
        reveal(app.buttons["copy-url"], in: app)
        app.buttons["copy-url"].tap()
        XCTAssertTrue(app.buttons["Copied"].waitForExistence(timeout: 3))
        snap("settings-chatgpt-setup")
    }

    func testDisconnectingChatGPT() {
        let app = openSettings(["-ui-scenario", "chatgpt"])
        let disconnect = app.buttons["disconnect-1"]
        reveal(disconnect, in: app)
        snap("settings-chatgpt-connected")
        disconnect.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Disconnect"].tap()
        XCTAssertTrue(el(app, "not-connected").waitForExistence(timeout: 5))
    }
}
