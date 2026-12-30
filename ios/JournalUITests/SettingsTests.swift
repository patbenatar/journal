import XCTest

final class SettingsTests: JournalUITestCase {
    private func openSettings(_ extra: [String] = [], dark: Bool = false) -> XCUIApplication {
        let app = launch(["-ui-route", "settings"] + extra, dark: dark)
        XCTAssertTrue(el(app, "template-11").waitForExistence(timeout: 10))
        return app
    }

    /// Opens a question's or renewal's own page from its row.
    private func openRow(_ app: XCUIApplication, _ id: String) {
        let row = app.buttons[id]
        reveal(row, in: app)
        row.tap()
    }

    /// Back to the list (or the page before).
    private func back(_ app: XCUIApplication) {
        // By id: today's page sits under the sheet with its own bar.
        let back = app.buttons["BackButton"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
    }

    /// Waits for an element's label to contain `text`.
    private func labelled(_ element: XCUIElement, _ text: String) -> Bool {
        let says = expectation(for: NSPredicate(format: "label CONTAINS %@", text), evaluatedWith: element)
        return XCTWaiter().wait(for: [says], timeout: 10) == .completed
    }

    func testSettingsLightAndDark() {
        let app = openSettings()
        // Each row: its words, and at most one line of state.
        XCTAssertTrue(labelled(app.buttons["template-12"], "With a message"))
        reveal(app.buttons["renewal-setting-34"], in: app)
        XCTAssertTrue(labelled(app.buttons["renewal-setting-34"], "3 ideas"))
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
        // It opens on its own page, ready for its words.
        let field = el(app, "template-body--1")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15), "a new question takes the cursor")
        dismissKeyboardTip(app)
        app.typeText("What did I learn today?")
        XCTAssertTrue(el(app, "save-saved").waitForExistence(timeout: 5))
        snap("settings-question-page")
        back(app)
        XCTAssertTrue(labelled(app.buttons["template--1"], "What did I learn today?"), "the list shows it")
    }

    /// A question added in Settings joins today's page, to answer straight away.
    func testANewQuestionJoinsTodaysPage() {
        let app = waitForToday(launch())
        openMenu(app, "Settings")
        XCTAssertTrue(el(app, "template-11").waitForExistence(timeout: 10))
        app.buttons["add-fixed"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15))
        dismissKeyboardTip(app)
        app.typeText("What did I learn today?")
        XCTAssertTrue(el(app, "save-saved").waitForExistence(timeout: 5))
        back(app)
        app.buttons["settings-done"].tap()

        // The fixtures give the new template id 501 and its copy on the page 502.
        let card = app.buttons["stacked-prompt-502"]
        XCTAssertTrue(card.waitForExistence(timeout: 10), "it's on today's page")
        XCTAssertTrue(card.label.contains("What did I learn today?"))
        card.tap()
        let response = el(app, "response-502")
        XCTAssertTrue(response.waitForExistence(timeout: 5))
        response.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15))
        type("That rest counts too.", into: response)
        XCTAssertTrue(waitForValue(response, "That rest counts too."))
        snap("settings-question-joins-today")
    }

    func testPausingAQuestionAndResumingIt() {
        let app = waitForToday(launch())
        XCTAssertTrue(el(app, "question-2").waitForExistence(timeout: 5), "What am I avoiding today? is open")
        openMenu(app, "Settings")
        XCTAssertTrue(el(app, "template-12").waitForExistence(timeout: 10))
        openRow(app, "template-12")
        let pause = app.buttons["template-12-pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        // One tap pauses it, with nothing more to confirm.
        pause.tap()
        let days = el(app, "template-12-pause-days")
        XCTAssertTrue(days.waitForExistence(timeout: 5))
        XCTAssertTrue(labelled(days, "Paused for 3 days"))
        app.buttons["template-12-pause-days-Increment"].tap()
        XCTAssertTrue(labelled(days, "Paused for 4 days"))
        XCTAssertTrue(labelled(days, "Back on "))
        snap("settings-paused")
        XCTAssertTrue(el(app, "save-saved").waitForExistence(timeout: 5))
        back(app)
        // The row says so, and rests.
        XCTAssertTrue(labelled(app.buttons["template-12"], "Paused until"))
        snap("settings-paused-row")
        app.buttons["settings-done"].tap()

        // Off today's page; the answered one and the fresh one stay.
        XCTAssertTrue(el(app, "question-2").waitForNonExistence(timeout: 10), "a paused question leaves today's page")
        XCTAssertFalse(app.buttons["stacked-prompt-2"].exists)
        XCTAssertTrue(app.buttons["stacked-prompt-1"].exists || el(app, "prompt-card-1").exists)

        // Settings opened again (a new model, from the server) still have it paused.
        openMenu(app, "Settings")
        XCTAssertTrue(el(app, "template-12").waitForExistence(timeout: 10))
        XCTAssertTrue(labelled(app.buttons["template-12"], "Paused until"))
        openRow(app, "template-12")
        let resume = app.buttons["template-12-resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        XCTAssertTrue(labelled(el(app, "template-12-pause-days"), "Paused for 4 days"))
        resume.tap()
        XCTAssertTrue(app.buttons["template-12-pause"].waitForExistence(timeout: 5))
        back(app)
        app.buttons["settings-done"].tap()
        XCTAssertTrue(app.buttons["stacked-prompt-2"].waitForExistence(timeout: 10) || el(app, "prompt-card-2").waitForExistence(timeout: 5),
                      "resuming brings it back at once")
    }

    func testSwipingARowPausesIt() {
        let app = openSettings()
        let row = app.buttons["template-11"]
        row.swipeRight()
        let pause = app.buttons["Pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        snap("settings-swipe-pause")
        pause.tap()
        XCTAssertTrue(labelled(row, "Paused until"), "one tap pauses it")
        row.swipeRight()
        let resume = app.buttons["Resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        resume.tap()
        let rested = expectation(for: NSPredicate(format: "NOT (label CONTAINS 'Paused')"), evaluatedWith: row)
        XCTAssertEqual(XCTWaiter().wait(for: [rested], timeout: 5), .completed)
    }

    func testPausingARenewal() {
        let app = waitForToday(launch())
        XCTAssertTrue(el(app, "renewal-41").waitForExistence(timeout: 10))
        openMenu(app, "Settings")
        XCTAssertTrue(el(app, "template-11").waitForExistence(timeout: 10))
        openRow(app, "renewal-setting-31")
        let pause = app.buttons["renewal-31-pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        snap("settings-renewal-page")
        pause.tap()
        XCTAssertTrue(el(app, "renewal-31-pause-days").waitForExistence(timeout: 5))
        XCTAssertTrue(labelled(el(app, "renewal-31-pause-days"), "Paused for 3 days"))
        XCTAssertTrue(el(app, "save-saved").waitForExistence(timeout: 5))
        back(app)
        XCTAssertTrue(labelled(app.buttons["renewal-setting-31"], "Paused until"))
        app.buttons["settings-done"].tap()
        XCTAssertTrue(el(app, "renewal-41").waitForNonExistence(timeout: 10), "a paused renewal leaves today's page")
        XCTAssertTrue(el(app, "renewal-43").exists, "the others stay")
    }

    func testReorderingAndRemovingARenewal() {
        let app = openSettings()
        let reorder = app.buttons["reorder-renewals"]
        reveal(reorder, in: app)
        reorder.tap()
        XCTAssertTrue(labelled(app.buttons["reorder-renewals"], "Done"))
        snap("settings-reorder")
        // The row gains a remove control, which joins its label.
        XCTAssertTrue(labelled(app.buttons["renewal-setting-31"], "Remove"), "each row can be removed while reordering")
        app.buttons["reorder-renewals"].tap()
        XCTAssertTrue(labelled(app.buttons["reorder-renewals"], "Reorder"))
    }

    func testDeletingFromItsPage() {
        let app = openSettings()
        openRow(app, "renewal-setting-33")
        let delete = app.buttons["delete-setting"]
        reveal(delete, in: app)
        delete.tap()
        // The dialog's button, not the row under it (same label).
        let confirm = app.buttons.matching(NSPredicate(format: "label == 'Delete this renewal' AND identifier != 'delete-setting'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.buttons["renewal-setting-33"].waitForNonExistence(timeout: 5), "gone from the list")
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
        XCTAssertTrue(el(app, "renewal-setting-34").exists, "existing renewals are listed")
        add.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15), "a new renewal takes the cursor")
        dismissKeyboardTip(app)
        let name = el(app, "renewal-name--1")
        name.typeText("Drink a glass of water")
        XCTAssertTrue(waitForValue(name, "Drink a glass of water"))
        // Return puts the keyboard away so the rest of the page can be reached.
        name.typeText("\n")
        XCTAssertTrue(waitForGone(app.keyboards.firstMatch))

        let often = el(app, "renewal-often--1")
        XCTAssertTrue(often.waitForExistence(timeout: 5))
        often.buttons["Now and then"].tap()
        XCTAssertTrue(app.staticTexts["Once every 3 days"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Next: tomorrow"].waitForExistence(timeout: 5))
        snap("settings-renewals")
        back(app)
        let row = app.buttons["renewal-setting--1"]
        reveal(row, in: app)
        XCTAssertTrue(labelled(row, "Every 3 days"))
    }

    func testARenewalsIdeas() {
        let app = openSettings()
        openRow(app, "renewal-setting-34")
        let open = app.buttons["renewal-ideas-34"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        XCTAssertTrue(open.label.contains("3 ideas"))
        open.tap()
        XCTAssertTrue(el(app, "idea-2").waitForExistence(timeout: 5), "the ideas are listed")
        app.buttons["add-idea"].tap()
        let fresh = el(app, "idea-3")
        XCTAssertTrue(fresh.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15), "a new idea takes the cursor")
        dismissKeyboardTip(app)
        // Return starts the next idea, and lines that arrive together split up.
        fresh.typeText("A cousin\n")
        let next = el(app, "idea-4")
        XCTAssertTrue(next.waitForExistence(timeout: 5), "Return starts another idea")
        XCTAssertTrue(waitForValue(fresh, "A cousin"))
        XCTAssertFalse(el(app, "idea-5").exists, "just one")
        snap("settings-renewal-ideas")
        back(app)
        XCTAssertTrue(labelled(app.buttons["renewal-ideas-34"], "4 ideas"), "the count follows")
        back(app)
        XCTAssertTrue(labelled(app.buttons["renewal-setting-34"], "4 ideas"), "and the row's line")
    }

    func testARenewalsMessage() {
        let app = openSettings()
        openRow(app, "renewal-setting-31")
        let open = app.buttons["renewal-message-31"]
        reveal(open, in: app)
        XCTAssertTrue(open.label.contains("Add a message"))
        open.tap()
        let field = el(app, "message-field")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15), "an empty message takes the cursor")
        dismissKeyboardTip(app)
        type("- Notice three things you can hear", into: field)
        XCTAssertTrue(waitForValue(field, "- Notice three things you can hear"))
        snap("settings-renewal-message")
        back(app)
        XCTAssertTrue(labelled(app.buttons["renewal-message-31"], "Message"), "it now has one")
        XCTAssertFalse(app.buttons["renewal-message-31"].label.contains("Add"))
    }

    func testAQuestionsMessage() {
        let app = openSettings()
        // Everyday questions can carry one; fresh questions get theirs from ChatGPT.
        openRow(app, "template-13")
        XCTAssertTrue(el(app, "template-body-13").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["template-message-13"].exists)
        back(app)
        openRow(app, "template-11")
        let open = app.buttons["template-message-11"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        XCTAssertTrue(open.label.contains("Add a message"))
        open.tap()
        let field = el(app, "message-field")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15), "an empty message takes the cursor")
        dismissKeyboardTip(app)
        type("- Unclench your jaw", into: field)
        XCTAssertTrue(waitForValue(field, "- Unclench your jaw"))
        snap("settings-question-message")
        back(app)
        XCTAssertFalse(app.buttons["template-message-11"].label.contains("Add"), "it now has one")
        back(app)
        XCTAssertTrue(labelled(app.buttons["template-11"], "With a message"))
    }
}
