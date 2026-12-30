import XCTest

/// Today's page: one question open at a time, in a fixed order.
final class DayTests: JournalUITestCase {
    func testOpensOnTheFirstUnansweredQuestion() {
        let app = waitForToday(launch())
        XCTAssertTrue(el(app, "response-2").exists, "question 2 is the first without an answer")
        XCTAssertTrue(app.buttons["stacked-prompt-1"].exists, "question 1 waits in the pile above")
        XCTAssertTrue(app.buttons["stacked-prompt-3"].exists)
        XCTAssertTrue(app.buttons["stacked-notes"].exists)
        snap("day-light")

        app.terminate()
        waitForToday(launch(dark: true, hour: 21.5))
        snap("day-dark")
    }

    func testOpeningACardFocusesItAndSaves() {
        let app = waitForToday(launch(["-ui-saved-seconds", "5"]))
        app.buttons["stacked-prompt-3"].tap()
        let response = el(app, "response-3")
        XCTAssertTrue(response.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15), "opening a card raises the keyboard")
        dismissKeyboardTip(app)
        XCTAssertTrue(app.buttons["stacked-prompt-2"].exists, "the card that was open goes back to its place")
        snap("day-card-opened")

        type("I hope they'd just sit with me.", into: response)
        XCTAssertTrue(el(app, "save-saved").waitForExistence(timeout: 5), "writing saves by itself")
        XCTAssertFalse(el(app, "save-failed").exists, "and quietly")
    }

    func testALongAnswerKeepsTheWordsBeingWrittenInView() {
        let app = waitForToday(launch())
        app.buttons["stacked-prompt-3"].tap()
        let response = el(app, "response-3")
        XCTAssertTrue(response.waitForExistence(timeout: 5))
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 15))
        dismissKeyboardTip(app)
        let sentence = "I keep coming back to the walk by the water and how quiet it was. "
        for i in 0..<14 {
            type(sentence, into: response)
            // Past its first few lines the answer is as tall as its text, and,
            // typing at the end, its last line is the cursor's line.
            XCTAssertGreaterThanOrEqual((response.value as? String)?.count ?? 0, sentence.count * (i + 1) - 1, "every word typed arrives")
            if i == 8 { snap("day-long-answer-mid") }
            guard i >= 4 else { continue }
            XCTAssertLessThanOrEqual(response.frame.maxY, keyboard.frame.minY - 8, "the line being written stays above the keyboard")
        }
        // (An answer's reported frame stops at the screen, so check the page
        // moved instead: the question has gone up under the toolbar.)
        XCTAssertLessThan(el(app, "question-3").frame.maxY, app.navigationBars.firstMatch.frame.maxY,
                          "the page scrolled up as the answer grew")
        snap("day-long-answer-follows-cursor")

        // Dragging on the writing moves the page, never the text inside its box.
        // (Drags stay above the keyboard; one into it starts dismissing it.)
        let question = el(app, "question-3")
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let top = max(response.frame.minY, 0) + 120
        let before = question.frame.minY
        origin.withOffset(CGVector(dx: 200, dy: top)).press(forDuration: 0.01,
            thenDragTo: origin.withOffset(CGVector(dx: 200, dy: top + 200)), withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertGreaterThan(question.frame.minY, before + 100, "a drag on the answer scrolls the page")
    }

    func testOnlyASaveThatKeepsFailingIsShown() {
        let app = waitForToday(launch(["-ui-scenario", "saves-fail"]))
        app.buttons["stacked-prompt-3"].tap()
        let response = el(app, "response-3")
        XCTAssertTrue(response.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15))
        dismissKeyboardTip(app)
        type("Still here.", into: response)
        let failed = el(app, "save-failed")
        XCTAssertFalse(failed.waitForExistence(timeout: 2), "a first failure is retried quietly")
        XCTAssertTrue(failed.waitForExistence(timeout: 20), "saving that keeps failing says so")
        let pill = failed.frame
        let keyboard = app.keyboards.firstMatch.frame
        snap("day-not-saved")
        XCTAssertLessThanOrEqual(pill.maxY, keyboard.minY, "the pill floats above the keyboard")
        XCTAssertGreaterThan(pill.maxX, app.windows.firstMatch.frame.maxX - 40, "against the right edge")
    }

    func testOpeningACardBelowALongAnswerGlidesItToTheTop() {
        let app = waitForToday(launch(["-ui-scenario", "long"]))
        app.buttons["stacked-prompt-2"].tap()  // the long one, above
        XCTAssertTrue(el(app, "prompt-card-2").waitForExistence(timeout: 5))
        app.swipeUp(velocity: .fast)
        app.swipeUp(velocity: .fast)
        let notes = app.buttons["stacked-notes"]
        XCTAssertTrue(notes.waitForExistence(timeout: 5))
        notes.tap()
        let card = el(app, "notes-card")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        sleep(1)
        let barBottom = app.navigationBars.firstMatch.frame.maxY
        XCTAssertGreaterThanOrEqual(card.frame.minY, barBottom - 1, "the opened card isn't hidden under the toolbar")
        XCTAssertLessThan(card.frame.minY, barBottom + 300, "the opened card glides up into view")
        snap("day-opened-after-long-answer")
    }

    func testOpeningTheLastCardOnAShortPageGlidesItToTheTop() {
        let app = waitForToday(launch())
        let notes = app.buttons["stacked-notes"]
        XCTAssertTrue(notes.waitForExistence(timeout: 5))
        notes.tap()
        let card = el(app, "notes-card")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15))
        sleep(1)
        let barBottom = app.navigationBars.firstMatch.frame.maxY
        XCTAssertGreaterThanOrEqual(card.frame.minY, barBottom - 1, "the opened card isn't hidden under the toolbar")
        XCTAssertLessThan(card.frame.minY, barBottom + 40, "the opened card lands right under the toolbar")
        snap("day-opened-last-card")
    }

    func testScrollingDownStopsAtTheLastCard() {
        let app = waitForToday(launch())
        let last = app.buttons["stacked-notes"]
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        app.swipeUp(velocity: .fast)
        app.swipeUp(velocity: .fast)
        sleep(2)
        // It ends with the open card at the top, never scrolled on past it.
        let barBottom = app.navigationBars.firstMatch.frame.maxY
        XCTAssertGreaterThanOrEqual(el(app, "prompt-card-2").frame.minY, barBottom - 1, "no empty page below the last card")
        XCTAssertTrue(last.isHittable)
    }

    func testOpeningAnAnsweredCardLandsOnItsTopWithoutTheKeyboard() {
        let app = waitForToday(launch(["-ui-scenario", "long"]))
        // Start out writing in the empty card (open first), keyboard up.
        let fresh = el(app, "response-3")
        XCTAssertTrue(fresh.waitForExistence(timeout: 5))
        fresh.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15))
        dismissKeyboardTip(app)
        // Then open the long answer: it lands on its top, not its last line.
        app.buttons["stacked-prompt-2"].tap()
        let card = el(app, "prompt-card-2")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "the keyboard doesn't scroll to the end of the answer")
        let barBottom = app.navigationBars.firstMatch.frame.maxY
        XCTAssertGreaterThanOrEqual(card.frame.minY, barBottom - 1)
        XCTAssertLessThan(card.frame.minY, barBottom + 40, "the card's top lands right under the toolbar")
        snap("day-opened-answered-card")
        // Tapping into the writing carries on from there.
        el(app, "response-2").tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15))
    }

    func testAQuestionsMessageOpensInASheet() {
        let app = waitForToday(launch())
        // What am I avoiding today? (2) is open, with more to read.
        let read = app.buttons["prompt-read-2"]
        XCTAssertTrue(read.waitForExistence(timeout: 10))
        read.tap()
        let sheet = el(app, "prompt-sheet")
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Where it hides"].waitForExistence(timeout: 5), "set out from its Markdown")
        XCTAssertTrue(app.staticTexts["The task you keep moving to tomorrow."].exists)
        snap("question-message")
        app.buttons["prompt-sheet-close"].tap()
        XCTAssertTrue(waitForGone(sheet))
        XCTAssertTrue(el(app, "response-2").exists, "the card stays open")

        // A question without one has nothing to open.
        app.buttons["stacked-prompt-3"].tap()
        XCTAssertTrue(el(app, "response-3").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["prompt-read-3"].exists)
    }

    func testAQuestionChatGPTAddedReadsLikeItsOthers() {
        let app = waitForToday(launch(["-ui-scenario", "chatgpt-added"]))
        let card = app.buttons["stacked-prompt-4"]
        reveal(card, in: app)
        card.tap()
        let question = el(app, "question-4")
        XCTAssertTrue(question.waitForExistence(timeout: 5), "its words are a question, not a field to edit")
        XCTAssertFalse(el(app, "prompt-body-4").exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Written for you by ChatGPT")).firstMatch.exists, "it says who wrote it")
        XCTAssertFalse(app.staticTexts["Your question"].exists)
        snap("day-chatgpt-added")

        let read = app.buttons["prompt-read-4"]
        XCTAssertTrue(read.waitForExistence(timeout: 5))
        read.tap()
        let sheet = el(app, "prompt-sheet")
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "An old friend you miss")).firstMatch.waitForExistence(timeout: 5))
        app.buttons["prompt-sheet-close"].tap()
        XCTAssertTrue(waitForGone(sheet))

        let response = el(app, "response-4")
        XCTAssertTrue(response.waitForExistence(timeout: 5))
        response.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15))
        dismissKeyboardTip(app)
        response.typeText("My sister.")
        XCTAssertTrue(waitForValue(response, "My sister."), "it takes an answer like any other")
    }

    func testTappingAnOpenQuestionFoldsItsCard() {
        let app = waitForToday(launch())
        app.buttons["stacked-prompt-1"].tap()
        let question = el(app, "question-1")
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        question.tap()
        XCTAssertTrue(app.buttons["stacked-prompt-1"].waitForExistence(timeout: 5), "the card folds back into the pile")
        XCTAssertFalse(el(app, "prompt-card-1").exists)
        XCTAssertFalse(el(app, "prompt-card-2").exists, "no card is open")
        snap("day-all-folded")
        app.buttons["stacked-prompt-2"].tap()
        XCTAssertTrue(el(app, "prompt-card-2").waitForExistence(timeout: 5), "a folded pile still opens")
        sleep(1)
        let barBottom = app.navigationBars.firstMatch.frame.maxY
        XCTAssertLessThan(el(app, "prompt-card-2").frame.minY, barBottom + 40, "and its card glides up to the top")
        XCTAssertGreaterThanOrEqual(el(app, "prompt-card-2").frame.minY, barBottom - 1)

        // With every card open, only the tapped one folds.
        app.buttons["toggle-view"].tap()
        XCTAssertTrue(el(app, "question-1").waitForExistence(timeout: 5))
        el(app, "question-1").tap()
        XCTAssertTrue(app.buttons["stacked-prompt-1"].waitForExistence(timeout: 5))
        XCTAssertTrue(el(app, "response-2").exists, "the others stay open")
        snap("day-all-open-one-folded")
        // The folded card can end up under the floating header; bring it back down first.
        app.swipeDown()
        app.buttons["stacked-prompt-1"].tap()
        XCTAssertTrue(el(app, "response-1").waitForExistence(timeout: 5))
    }

    func testShowAllAndBack() {
        let app = waitForToday(launch())
        app.buttons["toggle-view"].tap()
        for id in ["response-1", "response-2", "response-3", "notes"] {
            XCTAssertTrue(el(app, id).waitForExistence(timeout: 5), "\(id) is open")
        }
        XCTAssertFalse(app.buttons["stacked-prompt-1"].exists)
        snap("day-all-open")
        app.buttons["toggle-view"].tap()
        // Every card folds back into the pile, the first one too.
        for id in [1, 2, 3] {
            XCTAssertTrue(app.buttons["stacked-prompt-\(id)"].waitForExistence(timeout: 5), "card \(id) is folded")
        }
        XCTAssertFalse(el(app, "response-1").exists, "the first card folds too")
        XCTAssertFalse(el(app, "notes").exists, "and so does the notes card")
    }

    func testAddingYourOwnQuestion() {
        let app = waitForToday(launch())
        app.buttons["add-prompt"].tap()
        // Made on the device first, with a local id until the server has it.
        let body = el(app, "prompt-body--1")
        XCTAssertTrue(body.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 15))
        dismissKeyboardTip(app)
        body.typeText("What do I want from this weekend?")
        snap("day-own-question")
    }

    func testRemovingAQuestion() {
        let app = waitForToday(launch())
        app.buttons["stacked-prompt-3"].tap()
        let options = app.buttons["prompt-options-3"]
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        options.tap()
        XCTAssertTrue(app.buttons["Ask for a different question"].waitForExistence(timeout: 5))
        snap("day-question-options")
        app.buttons["Remove from today's page"].tap()
        XCTAssertTrue(el(app, "prompt-card-3").waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["stacked-prompt-3"].exists)
    }

    func testPausingAQuestionFromItsCard() {
        let app = waitForToday(launch())
        XCTAssertTrue(el(app, "question-2").waitForExistence(timeout: 5), "What am I avoiding today? is open")
        app.buttons["prompt-options-2"].tap()
        let pause = app.buttons["pause-prompt-2"]
        XCTAssertTrue(pause.waitForExistence(timeout: 5))
        pause.tap()
        let week = app.buttons["For a week"]
        XCTAssertTrue(week.waitForExistence(timeout: 5))
        snap("day-pause-question")
        week.tap()
        XCTAssertTrue(el(app, "question-2").waitForNonExistence(timeout: 5), "it leaves today's page")
        XCTAssertFalse(app.buttons["stacked-prompt-2"].exists)
        XCTAssertTrue(el(app, "save-saved").waitForExistence(timeout: 10))

        // Settings (from the server) show it paused for the week.
        openMenu(app, "Settings")
        let row = app.buttons["template-12"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("Paused until"))
        row.tap()
        let days = el(app, "template-12-pause-days")
        XCTAssertTrue(days.waitForExistence(timeout: 10))
        XCTAssertTrue(NSPredicate(format: "label CONTAINS %@", "Paused for 7 days").evaluate(with: days))
        app.buttons["BackButton"].firstMatch.tap()
        app.buttons["settings-done"].tap()
        // Coming back to the page, it's still off it.
        XCTAssertTrue(el(app, "question-2").waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["stacked-prompt-2"].exists)
    }

    func testPausingAnAnsweredQuestionKeepsItToday() {
        let app = waitForToday(launch())
        let card = app.buttons["stacked-prompt-1"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        let options = app.buttons["prompt-options-1"]
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        options.tap()
        app.buttons["pause-prompt-1"].tap()
        let three = app.buttons["For 3 days"]
        XCTAssertTrue(three.waitForExistence(timeout: 5))
        three.tap()
        XCTAssertTrue(el(app, "save-saved").waitForExistence(timeout: 10))
        XCTAssertTrue(el(app, "question-1").exists, "what you wrote today stays")
    }

    func testWaitingForChatGPT() {
        let app = waitForToday(launch(["-ui-scenario", "waiting"]))
        app.buttons["stacked-prompt-3"].tap()
        XCTAssertTrue(el(app, "prompt-waiting").waitForExistence(timeout: 5))
        app.buttons["prompt-options-3"].tap()
        XCTAssertTrue(app.buttons["Don't wait, write one now"].waitForExistence(timeout: 5))
        snap("day-waiting-for-chatgpt")
        app.buttons["Don't wait, write one now"].tap()
        XCTAssertTrue(el(app, "prompt-pending").waitForExistence(timeout: 5))
    }

    func testAQuestionBeingWritten() {
        let app = waitForToday(launch(["-ui-scenario", "pending"]))
        app.buttons["stacked-prompt-3"].tap()
        XCTAssertTrue(el(app, "prompt-pending").waitForExistence(timeout: 5))
        snap("day-question-pending")
    }
}
