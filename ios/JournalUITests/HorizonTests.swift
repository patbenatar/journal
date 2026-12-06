import XCTest

/// The horizon at different times of day, light and dark, for review.
final class HorizonTests: JournalUITestCase {
    private let moments: [(String, Double)] = [
        ("05h30-before-dawn", 5.5), ("07h00-dawn", 7), ("12h00-midday", 12),
        ("16h30-afternoon", 16.5), ("19h00-dusk", 19), ("23h00-night", 23),
    ]

    func testThroughTheDayLight() {
        for (name, hour) in moments {
            let app = waitForToday(launch(hour: hour))
            sleep(1)
            snap("horizon-\(name)-light")
            app.terminate()
        }
    }

    func testThroughTheDayDark() {
        for (name, hour) in moments {
            let app = waitForToday(launch(dark: true, hour: hour))
            sleep(1)
            snap("horizon-\(name)-dark")
            app.terminate()
        }
    }
}
