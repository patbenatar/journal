import XCTest

/// Today's line: renewals and questions finishing onto it, the full list of
/// renewals, and the finale (fixtures: Walk 41, Stretch 42 already done, Read
/// 43, Call 44 now and then; question 1 answered, 2 and 3 not: 2 of 7 done).
final class RenewalsTests: JournalUITestCase {
    private func line(_ app: XCUIApplication) -> XCUIElement { el(app, "day-line") }

    /// Writes into an open question, then taps the question to fold its card.
    private func answerAndFold(_ app: XCUIApplication, _ id: Int, _ text: String) {
        let response = el(app, "response-\(id)")
        XCTAssertTrue(response.waitForExistence(timeout: 5))
        response.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15))
        dismissKeyboardTip(app)
        response.typeText(text)
        let landed = expectation(for: NSPredicate(format: "value CONTAINS %@", text.trimmingCharacters(in: .whitespaces)), evaluatedWith: response)
        XCTAssertEqual(XCTWaiter().wait(for: [landed], timeout: 8), .completed, "the words arrive")
        el(app, "question-\(id)").tap()
        XCTAssertTrue(app.buttons["stacked-prompt-\(id)"].waitForExistence(timeout: 5), "the card folds")
    }

    func testFinishingOneSendsItToTheLine() {
        let app = waitForToday(launch())
        let walk = app.buttons["renewal-41"]
        XCTAssertTrue(walk.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["renewal-42"].exists, "finished ones are tucked away")
        XCTAssertEqual(line(app).label, "2 of 7 done")
        snap("renewals-day")

        walk.tap()
        XCTAssertTrue(waitForGone(walk), "a finished renewal leaves the list")
        XCTAssertEqual(line(app).label, "3 of 7 done")
        XCTAssertTrue(app.buttons["renewal-43"].exists)
        snap("renewals-one-more-done")
    }

    func testAnsweringAQuestionSendsItToTheLine() {
        let app = waitForToday(launch())
        XCTAssertTrue(line(app).waitForExistence(timeout: 10))
        XCTAssertEqual(line(app).label, "2 of 7 done")

        // A word or two isn't enough.
        let response = el(app, "response-2")
        XCTAssertTrue(response.waitForExistence(timeout: 5))
        response.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15))
        dismissKeyboardTip(app)
        response.typeText("Not yet")
        el(app, "question-2").tap()
        XCTAssertTrue(app.buttons["stacked-prompt-2"].waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertEqual(line(app).label, "2 of 7 done", "two words don't count")

        // A few words, then folding the card, does.
        app.buttons["stacked-prompt-2"].tap()
        answerAndFold(app, 2, " the email to my landlord")
        XCTAssertTrue(waitForValue(app.buttons["stacked-prompt-2"], "Done"))
        snap("question-mark-in-flight")
        sleep(2)
        XCTAssertEqual(line(app).label, "3 of 7 done")
        snap("question-on-the-line")
    }

    func testTheFullListStaysOpen() {
        let app = waitForToday(launch())
        let toggle = line(app)
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        toggle.tap()
        let stretch = app.buttons["renewal-42"]
        XCTAssertTrue(stretch.waitForExistence(timeout: 5), "the full list shows finished ones")
        XCTAssertEqual(stretch.value as? String, "Done")

        // Finishing one with the list open keeps it open, and the row.
        let walk = app.buttons["renewal-41"]
        walk.tap()
        XCTAssertTrue(waitForValue(walk, "Done"))
        sleep(2)
        XCTAssertTrue(walk.exists, "the row stays in the open list")
        XCTAssertTrue(stretch.exists)
        snap("renewals-expanded")

        // Tapping a finished one undoes it; the list still stays open.
        stretch.tap()
        XCTAssertTrue(waitForValue(stretch, "Not done yet"))
        XCTAssertEqual(line(app).label, "2 of 7 done")
        walk.tap()
        XCTAssertTrue(waitForValue(walk, "Not done yet"))
        walk.tap()
        XCTAssertTrue(waitForValue(walk, "Done"))
        sleep(1)
        XCTAssertTrue(stretch.exists && walk.exists)

        // And it's remembered on this device.
        app.terminate()
        let again = waitForToday(launch(fresh: false))
        XCTAssertTrue(again.buttons["renewal-42"].waitForExistence(timeout: 10), "the open list is remembered")
    }

    func testARenewalBringsItsIdea() {
        let app = waitForToday(launch())
        let idea = el(app, "renewal-idea-44")
        XCTAssertTrue(idea.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["renewal-44"].label.contains("Your sister, about nothing in particular"))
        snap("renewals-idea")
    }

    func testAMessageOpensInASheetAndFinishesFromThere() {
        let app = waitForToday(launch())
        // Read before bed (43) has a message: a small page after its name.
        XCTAssertTrue(el(app, "renewal-has-message-43").waitForExistence(timeout: 10))
        app.buttons["renewal-open-43"].tap()
        let sheet = el(app, "renewal-sheet")
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "the rest of the row opens the message")
        XCTAssertTrue(app.staticTexts["Before sleep"].waitForExistence(timeout: 5), "set out from its Markdown")
        XCTAssertTrue(app.staticTexts["Put the phone in the other room."].exists)
        snap("renewal-message")
        app.buttons["renewal-sheet-close"].tap()
        XCTAssertTrue(waitForGone(sheet))
        XCTAssertEqual(line(app).label, "2 of 7 done", "closing it finishes nothing")

        // Its circle in the sheet finishes it like the row's: the sheet goes and the mark lands.
        app.buttons["renewal-open-43"].tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        // Wait for the sheet to finish rising: a tap on its circle while it
        // slides up can miss.
        XCTAssertTrue(app.staticTexts["Before sleep"].waitForExistence(timeout: 5))
        let done = app.buttons["renewal-sheet-done"]
        waitForStill(done)
        done.tap()
        XCTAssertTrue(waitForGone(sheet), "the sheet goes as the mark flies")
        XCTAssertTrue(waitForGone(app.buttons["renewal-43"]), "and the row leaves the list")
        let landed = expectation(for: NSPredicate(format: "label == '3 of 7 done'"), evaluatedWith: line(app))
        XCTAssertEqual(XCTWaiter().wait(for: [landed], timeout: 5), .completed)
    }

    func testFinishingTheDay() {
        let app = waitForToday(launch(hour: 7))
        for id in [41, 43, 44] {
            let row = app.buttons["renewal-\(id)"]
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.tap()
            XCTAssertTrue(waitForGone(row))
        }
        XCTAssertEqual(line(app).value as? String ?? "", "", "the questions are still to come")
        answerAndFold(app, 2, "The email to my landlord")
        app.buttons["stacked-prompt-3"].tap()
        answerAndFold(app, 3, "That they would just stay")
        XCTAssertTrue(waitForValue(line(app), "All done"), "the finale plays once the last mark lands")
        sleep(3)
        snap("renewals-finale-dawn")
    }

    /// Every part of the day's marks and finale, light and dark.
    func testThroughTheDay() {
        for (name, hour) in [("dawn", 7.0), ("day", 12.0), ("dusk", 19.25), ("night", 23.0)] {
            for dark in [false, true] {
                let app = waitForToday(launch(["-ui-scenario", "renewals-done"], dark: dark, hour: hour))
                XCTAssertTrue(waitForValue(line(app), "All done"))
                line(app).tap()
                XCTAssertTrue(app.buttons["renewal-41"].waitForExistence(timeout: 5))
                snap("renewals-\(name)-\(dark ? "dark" : "light")")
                app.terminate()
            }
        }
    }

    func testAPastDayKeepsItsRenewals() {
        let app = launch(["-ui-route", "day:\(DayDateHelper.iso(daysAgo: 1))"])
        XCTAssertTrue(line(app).waitForExistence(timeout: 15))
        XCTAssertEqual(line(app).label, "4 of 6 done")
        XCTAssertTrue(app.buttons["renewal-143"].exists)
        snap("renewals-past-day")
    }

    func testNoRenewalsStillALineForTheQuestions() {
        let app = waitForToday(launch(["-ui-scenario", "no-renewals"]))
        XCTAssertTrue(line(app).waitForExistence(timeout: 10))
        XCTAssertEqual(line(app).label, "1 of 3 done")
        XCTAssertFalse(el(app, "renewals").exists)
        snap("line-without-renewals")
    }
}

enum DayDateHelper {
    /// A day before today, as yyyy-MM-dd, that the fixtures have a page for
    /// (they leave out every third day of the month).
    static func iso(daysAgo: Int) -> String {
        var offset = daysAgo
        while true {
            let date = Calendar.current.date(byAdding: .day, value: -offset, to: Date())!
            let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
            if c.day! % 3 != 0 { return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!) }
            offset += 1
        }
    }
}
