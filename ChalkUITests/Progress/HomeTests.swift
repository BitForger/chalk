import XCTest

final class HomeTests: XCTestCase {
    @MainActor
    func testPinnedExerciseOpensItsProgress() {
        let app = XCUIApplication()
        app.launchArguments = ["-in-memory", "-sample-data", "-skip-onboarding"]
        app.launch()
        app.buttons["Home"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["This Week"].waitForExistence(timeout: 10))

        let pin = app.buttons["Pin Exercises"]
        for _ in 0..<8 where !pin.isHittable { app.swipeUp() }
        pin.tap()
        let squat = app.buttons["Pin Barbell Squat"]
        XCTAssertTrue(squat.waitForExistence(timeout: 5))
        squat.tap()
        app.navigationBars.buttons["Close"].tap()

        let card = app.buttons["Barbell Squat"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        for _ in 0..<4 where !card.isHittable { app.swipeUp() }
        card.tap()
        XCTAssertTrue(app.staticTexts["Records"].waitForExistence(timeout: 5))
    }
}
