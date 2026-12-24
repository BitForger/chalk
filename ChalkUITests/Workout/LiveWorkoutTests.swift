import XCTest

final class LiveWorkoutTests: XCTestCase {
    /// The main journey: pick exercises, log a set, finish, find it in History.
    @MainActor
    func testStartPickLogAndFinish() {
        let app = XCUIApplication()
        app.launchArguments = ["-in-memory", "-sample-data", "-skip-onboarding"]
        app.launch()

        let start = app.buttons["Start Empty Workout"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        start.tap()
        app.buttons["Add Exercises"].firstMatch.tap()
        exercise("Barbell Deadlift", in: app).tap()
        exercise("Barbell Squat", in: app).tap()
        app.buttons["Add 2 Exercises"].firstMatch.tap()

        // The deadlift was picked first, so its set comes first.
        let weight = app.textFields.matching(NSPredicate(format: "label BEGINSWITH 'Set 1, Weight'")).firstMatch
        XCTAssertTrue(weight.waitForExistence(timeout: 10))
        let deadlift = app.buttons["Barbell Deadlift"].firstMatch
        let squat = app.buttons["Barbell Squat"].firstMatch
        XCTAssertLessThan(deadlift.frame.minY, squat.frame.minY)

        weight.tap()
        weight.typeText("102.5")
        app.buttons["Next"].firstMatch.tap()
        app.textFields["Set 1, Reps"].firstMatch.typeText("5")
        app.buttons["Set 1 complete"].firstMatch.tap()

        // Completing a set starts the rest timer, which asks about notifications the first time.
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        XCTAssertTrue(app.buttons["Skip rest"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Set 1 complete"].firstMatch.isSelected)
        XCTAssertEqual(weight.value as? String, "102.5")

        app.buttons["Finish"].firstMatch.tap()
        let confirm = app.buttons["Finish Workout"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.staticTexts["Workout Saved"].waitForExistence(timeout: 5))
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Skip rest"].exists)

        app.buttons["History"].firstMatch.tap()
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Barbell Deadlift'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))

        // A question that closes its own screen once left iOS 27 unable to open anything else.
        row.tap()
        let edit = app.buttons["Edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()
        XCTAssertTrue(app.navigationBars["Edit Workout"].waitForExistence(timeout: 5))
    }

    /// Removes a set, an exercise and the whole workout, each with a question, and checks that sheets still open.
    @MainActor
    func testQuestionsLeaveTheAppUsable() {
        let app = XCUIApplication()
        app.launchArguments = ["-in-memory", "-sample-data", "-skip-onboarding"]
        app.launch()
        let start = app.buttons["Start Workout A"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        start.tap()

        let options = app.buttons["Options for Barbell Squat"].firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 10))
        app.buttons["Set 1, Working Set"].firstMatch.tap()
        app.buttons["Delete Set"].firstMatch.tap()
        confirm("Delete Set", in: app)
        options.tap()
        app.buttons["Remove Exercise"].firstMatch.tap()
        confirm("Remove Exercise", in: app)
        XCTAssertTrue(options.waitForNonExistence(timeout: 5))

        let workoutOptions = app.buttons["Workout Options"].firstMatch
        workoutOptions.tap()
        app.buttons["Discard Workout"].firstMatch.tap()
        confirm("Discard Workout", in: app)
        XCTAssertTrue(start.waitForExistence(timeout: 5))

        app.buttons["New Routine"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["New Routine"].waitForExistence(timeout: 5))
    }

    /// A weight as long as 176.37 once sent the layout into an endless loop at this size.
    @MainActor
    func testLongWeightsAtTheLargestTextSize() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-in-memory", "-sample-data", "-skip-onboarding",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()
        let start = app.buttons["Start Workout A"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        for _ in 0..<4 where !start.isHittable { app.swipeUp() }
        start.tap()
        let weight = app.textFields.matching(NSPredicate(format: "label BEGINSWITH 'Set 1, Weight'")).firstMatch
        for _ in 0..<4 where !weight.exists { app.swipeUp() }
        XCTAssertTrue(weight.waitForExistence(timeout: 10))
        weight.tap()
        XCTAssertTrue(app.buttons["Next"].firstMatch.waitForExistence(timeout: 5))
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.lifetime = .keepAlways
        add(picture)
    }

    @MainActor
    private func confirm(_ button: String, in app: XCUIApplication) {
        let answer = app.alerts.buttons[button].firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 5), "\(button) was not asked")
        answer.tap()
    }

    @MainActor
    private func exercise(_ name: String, in app: XCUIApplication) -> XCUIElement {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "\(name) is not in the picker")
        return row
    }
}
