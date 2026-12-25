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

    @MainActor
    func testDeletingFromTheSummaryLeadsToTheStartScreen() {
        let app = XCUIApplication()
        finishWorkoutA(app)
        app.buttons["View Workout"].firstMatch.tap()
        let delete = app.buttons["Delete Workout"].firstMatch
        XCTAssertTrue(app.buttons["Repeat Workout"].firstMatch.waitForExistence(timeout: 10))
        for _ in 0..<6 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        confirm("Delete Workout", in: app)

        XCTAssertTrue(app.buttons["Start Workout A"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Workout Saved"].exists)
        app.buttons["New Routine"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["New Routine"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testRepeatingFromTheSummaryShowsTheNewWorkout() {
        let app = XCUIApplication()
        finishWorkoutA(app)
        app.buttons["View Workout"].firstMatch.tap()
        let again = app.buttons["Repeat Workout"].firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 10))
        again.tap()

        XCTAssertTrue(app.buttons["Workout Options"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["BackButton"].exists)
        XCTAssertFalse(again.exists)
    }

    /// The bar shows on the other tabs only while a workout runs, and coming and going leaves those tabs as they were.
    @MainActor
    func testRunningWorkoutBarFollowsTheWorkout() {
        let app = XCUIApplication()
        app.launchArguments = ["-in-memory", "-sample-data", "-skip-onboarding"]
        app.launch()
        let start = app.buttons["Start Workout A"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        let bar = app.buttons["Workout in Progress"].firstMatch

        app.buttons["History"].firstMatch.tap()
        let rows = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Workout '"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
        app.swipeUp()
        app.swipeUp()
        // On iPad the column's title settles higher the first time the tab comes back, with or without a workout.
        app.buttons["Home"].firstMatch.tap()
        app.buttons["History"].firstMatch.tap()
        let row = rows.allElementsBoundByIndex.first { $0.isHittable } ?? rows.firstMatch
        let label = row.label
        let position = row.frame.minY
        XCTAssertFalse(bar.exists)

        app.buttons["Workout"].firstMatch.tap()
        start.tap()
        XCTAssertTrue(app.buttons["Workout Options"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(bar.exists)
        let title = app.textFields["Workout Title"].firstMatch
        title.tap()
        // Return closes the keyboard, which would cover the tab bar.
        title.typeText(" with a very long title that cannot fit on one line\n")

        for tab in ["Home", "History", "Exercises", "Settings"] {
            app.buttons[tab].firstMatch.tap()
            XCTAssertTrue(bar.waitForExistence(timeout: 5), "No running workout on \(tab)")
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = "Running workout on \(tab)"
            picture.lifetime = .keepAlways
            add(picture)
        }
        bar.tap()
        XCTAssertTrue(app.buttons["Workout Options"].firstMatch.waitForExistence(timeout: 5))

        app.buttons["Workout Options"].firstMatch.tap()
        app.buttons["Discard Workout"].firstMatch.tap()
        confirm("Discard Workout", in: app)
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        app.buttons["History"].firstMatch.tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
        let same = app.buttons[label].firstMatch
        XCTAssertTrue(same.exists)
        XCTAssertEqual(same.frame.minY, position, accuracy: 2)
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

    /// Launches, logs one set of the first routine and finishes, which leaves the summary showing.
    @MainActor
    private func finishWorkoutA(_ app: XCUIApplication) {
        app.launchArguments = ["-in-memory", "-sample-data", "-skip-onboarding"]
        app.launch()
        let start = app.buttons["Start Workout A"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        start.tap()
        let tick = app.buttons["Set 1 complete"].firstMatch
        XCTAssertTrue(tick.waitForExistence(timeout: 10))
        tick.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 2) { allow.tap() }
        app.buttons["Finish"].firstMatch.tap()
        confirm("Finish Workout", in: app)
        XCTAssertTrue(app.buttons["View Workout"].firstMatch.waitForExistence(timeout: 10))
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
