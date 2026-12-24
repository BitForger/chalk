import XCTest

final class ExercisePickerUITests: XCTestCase {
    @MainActor
    func testPickerReturnsExercisesInPickOrder() {
        let app = XCUIApplication()
        app.launchArguments = ["-in-memory", "-sample-data", "-skip-onboarding", "-exercise-picker-demo"]
        app.launch()
        app.buttons["Exercises"].firstMatch.tap()
        app.buttons["Picker Demo"].firstMatch.tap()
        app.buttons["Pick Several"].firstMatch.tap()

        let deadlift = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Barbell Deadlift'")).firstMatch
        XCTAssertTrue(deadlift.waitForExistence(timeout: 10))
        deadlift.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Barbell Squat'")).firstMatch.tap()
        app.buttons["Add 2 Exercises"].tap()

        app.buttons["Picker Demo"].firstMatch.tap()
        let result = NSPredicate(format: "label == 'Calls: 1. Barbell Deadlift, Barbell Squat'")
        XCTAssertTrue(app.descendants(matching: .any).matching(result).firstMatch.waitForExistence(timeout: 5))
    }
}
