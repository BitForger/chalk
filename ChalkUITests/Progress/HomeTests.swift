import XCTest

final class HomeTests: ChalkUITestCase {
    @MainActor
    func testPinnedExerciseOpensItsProgress() {
        let app = launchChalk(["-sample-data"])
        app.tab("Home").tapWhenThere()
        XCTAssertTrue(app.staticTexts["This Week"].appears())

        let pin = app.buttons["Pin Exercises"]
        app.reveal(pin)
        pin.tapWhenThere()
        let squat = app.buttons["Pin Barbell Squat"]
        squat.tapWhenThere()
        app.navigationBars.buttons["Close"].tapWhenThere()

        let card = app.buttons["Barbell Squat"]
        XCTAssertTrue(card.appears())
        app.reveal(card)
        card.tapWhenThere()
        XCTAssertTrue(app.staticTexts["Records"].appears())
    }
}
