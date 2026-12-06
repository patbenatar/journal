import XCTest

final class PastDaysTests: JournalUITestCase {
    private func yesterdayish(_ offset: Int) -> String {
        let date = Calendar.current.date(byAdding: .day, value: -offset, to: Date())!
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    func testPastDaysFromTheMenu() {
        let app = waitForToday(launch())
        openMenu(app, "Past days")
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'past-day-'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        snap("past-days")
        row.tap()
        XCTAssertTrue(el(app, "day-title").waitForExistence(timeout: 10))
        XCTAssertTrue(el(app, "day-page").waitForExistence(timeout: 10))
        snap("past-day")
    }

    func testADayWithoutAPageCanBeStarted() {
        // The fixtures leave out every day whose date is a multiple of 3.
        let missing = (1...6).map(yesterdayish).first { Int($0.suffix(2))! % 3 == 0 }!
        let app = launch(["-ui-route", "day:\(missing)"])
        let start = app.buttons["Start a page"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        snap("past-day-missing")
        start.tap()
        XCTAssertTrue(el(app, "day-page").waitForExistence(timeout: 10))
    }

    func testPastDaysDark() {
        let app = launch(["-ui-route", "past"], dark: true, hour: 22)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'past-day-'")).firstMatch.waitForExistence(timeout: 10))
        snap("past-days-dark")
    }
}
