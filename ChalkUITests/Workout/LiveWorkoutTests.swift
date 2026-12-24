import XCTest

final class LiveWorkoutTests: XCTestCase {
    @MainActor
    func testLogASetAndFinish() {
        let app = XCUIApplication()
        app.launchArguments = ["-in-memory", "-skip-onboarding", "-workout-demo"]
        app.launch()

        let weight = app.textFields.matching(NSPredicate(format: "label BEGINSWITH 'Set 1, Weight'")).firstMatch
        XCTAssertTrue(weight.waitForExistence(timeout: 20))
        weight.tap()
        weight.typeText("102.5")
        XCTAssertEqual(weight.value as? String, "102.5")
        app.buttons["Next"].tap()
        app.textFields["Set 1, Reps"].firstMatch.typeText("5")
        app.buttons["Set 1 complete"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Set 1 complete"].firstMatch.isSelected)
        XCTAssertEqual(weight.value as? String, "102.5")
        XCTAssertEqual(app.textFields["Set 1, Reps"].firstMatch.value as? String, "5")

        app.buttons["Finish"].tap()
        let confirm = app.buttons["Finish Workout"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.staticTexts["Workout Saved"].waitForExistence(timeout: 5))
    }
}
