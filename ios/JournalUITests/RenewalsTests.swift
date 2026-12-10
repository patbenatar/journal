import XCTest

/// Today's renewals: ticking them off onto the horizon line, the full list,
/// and the finale (fixtures: Walk 41, Stretch 42 already done, Read 43,
/// Call 44 now and then).
final class RenewalsTests: JournalUITestCase {
    private func line(_ app: XCUIApplication) -> XCUIElement { el(app, "renewals-line") }

    func testFinishingOneSendsItToTheLine() {
        let app = waitForToday(launch())
        let walk = app.buttons["renewal-41"]
        XCTAssertTrue(walk.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["renewal-42"].exists, "finished ones are tucked away")
        XCTAssertEqual(line(app).label, "1 of 4 renewals done")
        snap("renewals-day")

        walk.tap()
        XCTAssertTrue(waitForGone(walk), "a finished renewal leaves the list")
        XCTAssertEqual(line(app).label, "2 of 4 renewals done")
        XCTAssertTrue(app.buttons["renewal-43"].exists)
        snap("renewals-one-more-done")
    }

    func testTheFullListStaysOpen() {
        let app = waitForToday(launch())
        let toggle = app.buttons["renewals-toggle"]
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
        XCTAssertEqual(line(app).label, "1 of 4 renewals done")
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

    func testFinishingTheDay() {
        let app = waitForToday(launch(hour: 7))
        for id in [41, 43, 44] {
            let row = app.buttons["renewal-\(id)"]
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.tap()
            XCTAssertTrue(waitForGone(row))
        }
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
                app.buttons["renewals-toggle"].tap()
                XCTAssertTrue(app.buttons["renewal-41"].waitForExistence(timeout: 5))
                snap("renewals-\(name)-\(dark ? "dark" : "light")")
                app.terminate()
            }
        }
    }

    func testAPastDayKeepsItsRenewals() {
        let app = launch(["-ui-route", "day:\(DayDateHelper.iso(daysAgo: 1))"])
        XCTAssertTrue(el(app, "renewals-line").waitForExistence(timeout: 15))
        XCTAssertEqual(line(app).label, "2 of 3 renewals done")
        XCTAssertTrue(app.buttons["renewal-143"].exists)
        snap("renewals-past-day")
    }

    func testNoRenewalsNoSection() {
        let app = waitForToday(launch(["-ui-scenario", "no-renewals"]))
        XCTAssertFalse(el(app, "renewals").exists)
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
