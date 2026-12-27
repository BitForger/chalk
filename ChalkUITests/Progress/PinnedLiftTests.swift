import XCTest

final class PinnedLiftTests: ChalkUITestCase {
    @MainActor
    func testPinnedExerciseOpensItsProgress() {
        let app = launchChalk(["-sample-data"])
        app.tab("Progress").tapWhenThere()
        XCTAssertTrue(app.staticTexts["Lifts"].appears())

        let pin = app.buttons["Pin Exercises"]
        app.reveal(pin)
        pin.tapWhenThere()
        let row = app.buttons["Pin Bent Over Barbell Row"]
        row.tapWhenThere()
        app.navigationBars.buttons["Close"].tapWhenThere()

        let lift = app.buttons["Bent Over Barbell Row"]
        XCTAssertTrue(lift.appears())
        XCTAssertTrue(app.buttons["Edit Pinned Exercises"].exists)
        // Only the pinned ones are left.
        XCTAssertFalse(app.buttons["Barbell Squat"].exists)
        app.reveal(lift)
        lift.tapWhenThere()
        XCTAssertTrue(app.staticTexts["Records"].appears())
    }
}
