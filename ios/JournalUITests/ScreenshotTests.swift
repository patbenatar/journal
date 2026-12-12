import XCTest

/// The front door: sign in, today, settings, sign out.
final class ScreenshotTests: JournalUITestCase {
    func testSignInAndSignOut() {
        let app = launch(["-signed-out"], hour: 7)
        let email = app.textFields["email"]
        XCTAssertTrue(email.waitForExistence(timeout: 10))
        snap("01-sign-in")

        email.tap()
        dismissKeyboardTip(app)
        email.typeText("demo@example.com")
        app.secureTextFields["password"].tap()
        app.secureTextFields["password"].typeText("password123")
        app.buttons["submit"].tap()

        waitForToday(app)
        snap("02-today")

        openMenu(app, "Settings")
        XCTAssertTrue(el(app, "template-11").waitForExistence(timeout: 10))
        snap("03-settings")
        reveal(app.buttons["sign-out"], in: app)
        XCTAssertTrue(el(app, "settings-email").exists)
        app.buttons["sign-out"].tap()
        // The confirmation's button, not the row under it (same label).
        app.buttons.matching(NSPredicate(format: "label == 'Sign out' AND identifier != 'sign-out'")).firstMatch.tap()
        XCTAssertTrue(app.textFields["email"].waitForExistence(timeout: 10))
    }

    func testAWrongPasswordSaysSo() {
        let app = launch(["-signed-out"])
        let email = app.textFields["email"]
        XCTAssertTrue(email.waitForExistence(timeout: 10))
        email.tap()
        dismissKeyboardTip(app)
        email.typeText("demo@example.com")
        app.secureTextFields["password"].tap()
        app.secureTextFields["password"].typeText("wrong")
        app.buttons["submit"].tap()
        XCTAssertTrue(app.staticTexts["That email and password don't match."].waitForExistence(timeout: 10))
        snap("sign-in-wrong-password")
    }
}
