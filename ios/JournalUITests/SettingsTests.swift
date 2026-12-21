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

    /// A question added in Settings joins today's page, to answer straight away.
    func testANewQuestionJoinsTodaysPage() {
        let app = waitForToday(launch())
        openMenu(app, "Settings")
        XCTAssertTrue(el(app, "template-11").waitForExistence(timeout: 10))
        app.buttons["add-fixed"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        dismissKeyboardTip(app)
        app.typeText("What did I learn today?")
        XCTAssertTrue(el(app, "save-saved").waitForExistence(timeout: 5))
        app.buttons["settings-done"].tap()

        // The fixtures give the new template id 501 and its copy on the page 502.
        let card = app.buttons["stacked-prompt-502"]
        XCTAssertTrue(card.waitForExistence(timeout: 10), "it's on today's page")
        XCTAssertTrue(card.label.contains("What did I learn today?"))
        card.tap()
        let response = el(app, "response-502")
        XCTAssertTrue(response.waitForExistence(timeout: 5))
        response.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        response.typeText("That rest counts too.")
        XCTAssertTrue(waitForValue(response, "That rest counts too."))
        snap("settings-question-joins-today")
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

    func testAddingARenewalThatComesNowAndThen() {
        let app = openSettings()
        let add = app.buttons["add-renewal"]
        reveal(add, in: app)
        XCTAssertTrue(el(app, "renewal-name-34").exists, "existing renewals are listed")
        add.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "a new renewal takes the cursor")
        dismissKeyboardTip(app)
        let name = el(app, "renewal-name--1")
        name.typeText("Drink a glass of water")
        XCTAssertTrue(waitForValue(name, "Drink a glass of water"))
        // Return puts the keyboard away so the rest of the row can be reached.
        name.typeText("\n")
        XCTAssertTrue(waitForGone(app.keyboards.firstMatch))

        let often = el(app, "renewal-often--1")
        reveal(often, in: app)
        often.buttons["Now and then"].tap()
        XCTAssertTrue(app.staticTexts["Once every 3 days"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Next: tomorrow"].waitForExistence(timeout: 5))
        snap("settings-renewals")
    }

    func testARenewalsIdeas() {
        let app = openSettings()
        let open = app.buttons["renewal-ideas-34"]
        reveal(open, in: app)
        XCTAssertEqual(open.label, "3 ideas")
        open.tap()
        XCTAssertTrue(el(app, "idea-2").waitForExistence(timeout: 5), "the ideas are listed")
        app.buttons["add-idea"].tap()
        let fresh = el(app, "idea-3")
        XCTAssertTrue(fresh.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "a new idea takes the cursor")
        dismissKeyboardTip(app)
        // Return starts the next idea, and lines that arrive together split up.
        fresh.typeText("A cousin\n")
        let next = el(app, "idea-4")
        XCTAssertTrue(next.waitForExistence(timeout: 5), "Return starts another idea")
        XCTAssertTrue(waitForValue(fresh, "A cousin"))
        XCTAssertFalse(el(app, "idea-5").exists, "just one")
        snap("settings-renewal-ideas")
        app.navigationBars["Call someone I love"].buttons["BackButton"].tap()
        XCTAssertTrue(app.buttons["renewal-ideas-34"].waitForExistence(timeout: 5))
        let counted = expectation(for: NSPredicate(format: "label == '4 ideas'"), evaluatedWith: app.buttons["renewal-ideas-34"])
        XCTAssertEqual(XCTWaiter().wait(for: [counted], timeout: 5), .completed, "the count follows")
    }

    func testARenewalsMessage() {
        let app = openSettings()
        let open = app.buttons["renewal-message-31"]
        reveal(open, in: app)
        XCTAssertEqual(open.label, "Add a message")
        open.tap()
        let field = el(app, "message-field")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "an empty message takes the cursor")
        dismissKeyboardTip(app)
        field.typeText("- Notice three things you can hear")
        XCTAssertTrue(waitForValue(field, "- Notice three things you can hear"))
        snap("settings-renewal-message")
        app.navigationBars["Walk outside"].buttons["BackButton"].tap()
        let named = expectation(for: NSPredicate(format: "label == 'Message'"), evaluatedWith: app.buttons["renewal-message-31"])
        XCTAssertEqual(XCTWaiter().wait(for: [named], timeout: 5), .completed, "it now has one")
    }

    func testAQuestionsMessage() {
        let app = openSettings()
        // Everyday questions can carry one; fresh questions get theirs from ChatGPT.
        XCTAssertEqual(app.buttons["template-message-12"].label, "Message")
        XCTAssertFalse(app.buttons["template-message-13"].exists)
        let open = app.buttons["template-message-11"]
        XCTAssertEqual(open.label, "Add a message")
        open.tap()
        let field = el(app, "message-field")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "an empty message takes the cursor")
        dismissKeyboardTip(app)
        field.typeText("- Unclench your jaw")
        XCTAssertTrue(waitForValue(field, "- Unclench your jaw"))
        snap("settings-question-message")
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        let named = expectation(for: NSPredicate(format: "label == 'Message'"), evaluatedWith: app.buttons["template-message-11"])
        XCTAssertEqual(XCTWaiter().wait(for: [named], timeout: 5), .completed, "it now has one")
    }
}
