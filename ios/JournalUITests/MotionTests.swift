import XCTest

/// Motion that screenshots can't show: cards opening and settling, and the
/// horizon drifting. CI records the simulator while these run and uploads
/// frames (`ios-motion` artifact). Skipped by the main test run; see
/// .github/workflows/ios.yml.
final class MotionTests: JournalUITestCase {
    override func setUp() { continueAfterFailure = true }

    func test1CardsOpeningInPlace() {
        let app = waitForToday(launch(hour: 7, drifting: true))
        sleep(2)
        app.buttons["stacked-prompt-3"].tap()
        sleep(2)
        app.buttons["stacked-prompt-1"].tap()
        sleep(2)
        app.buttons["toggle-view"].tap()
        sleep(2)
        app.buttons["toggle-view"].tap()
        sleep(2)
    }

    func test2OpeningBelowALongAnswer() {
        let app = waitForToday(launch(["-ui-scenario", "long"], hour: 7, drifting: true))
        app.buttons["stacked-prompt-2"].tap()
        sleep(2)
        app.swipeUp(velocity: .fast)
        sleep(1)
        app.buttons["stacked-notes"].tap()
        sleep(3)
    }

    func test3HorizonAtDusk() {
        _ = waitForToday(launch(dark: true, hour: 19, drifting: true))
        sleep(8)  // the sky drifts; stars and water shimmer
    }

    func test4RenewalsGliding() {
        let app = waitForToday(launch(hour: 12, drifting: true))
        sleep(1)
        for id in [41, 43, 44] {
            app.buttons["renewal-\(id)"].tap()
            sleep(2)
        }
        sleep(4)  // the light runs along the line, then the bloom opens
    }
}
