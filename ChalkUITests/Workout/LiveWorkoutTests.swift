import XCTest

final class LiveWorkoutTests: ChalkUITestCase {
    /// The main journey: pick exercises, log a set, look around the other tabs, finish, find it in History.
    @MainActor
    func testStartPickLogAndFinish() {
        let app = launchChalk(["-sample-data"])

        let start = app.buttons["Start Empty Workout"].firstMatch
        start.tapWhenThere()
        app.buttons["Add Exercises"].firstMatch.tapWhenThere()
        exercise("Barbell Deadlift", in: app).tapWhenThere()
        exercise("Barbell Squat", in: app).tapWhenThere()
        app.buttons["Add 2 Exercises"].firstMatch.tapWhenThere()

        // The deadlift was picked first, so its set comes first.
        let weight = app.textFields.matching(NSPredicate(format: "label BEGINSWITH 'Set 1, Weight'")).firstMatch
        XCTAssertTrue(weight.appears())
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Options for '")).firstMatch
        XCTAssertEqual(first.label, "Options for Barbell Deadlift")
        // On a small screen the squat is below the edge, where the list doesn't have it yet.
        let squat = app.buttons["Barbell Squat"].firstMatch
        app.reveal(squat)
        XCTAssertTrue(squat.exists)
        app.reveal(weight, looking: .up)

        weight.tapWhenThere()
        weight.typeWhenFocused("102.5")
        app.buttons["Next"].firstMatch.tapWhenThere()
        app.textFields["Set 1, Reps"].firstMatch.typeWhenFocused("5")
        app.buttons["Set 1 complete"].firstMatch.tapWhenThere()

        // Completing a set starts the rest timer, which asks about notifications the first time.
        allowNotifications()
        XCTAssertTrue(app.buttons["Skip rest"].appears())
        XCTAssertTrue(app.buttons["Set 1 complete"].firstMatch.becomesSelected())
        XCTAssertEqual(weight.value as? String, "102.5")

        // Every tab opens and leads back to the running workout.
        let bar = app.buttons["Workout in Progress"].firstMatch
        for name in ["Home", "History", "Exercises", "Settings"] {
            let tab = app.tab(name)
            tab.tapWhenThere()
            XCTAssertTrue(tab.becomesSelected(), "\(name) tab did not open")
            XCTAssertTrue(bar.appears(), "No running workout on \(name)")
        }
        bar.tapWhenThere()

        app.buttons["Finish"].firstMatch.tapWhenThere()
        let confirm = app.buttons["Finish Workout"].firstMatch
        confirm.tapWhenThere()
        XCTAssertTrue(app.staticTexts["Workout Saved"].appears())
        app.buttons["Done"].firstMatch.tapWhenThere()
        XCTAssertTrue(start.appears())
        XCTAssertTrue(app.buttons["Skip rest"].disappears())

        app.tab("History").tapWhenThere()
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Barbell Deadlift'")).firstMatch
        XCTAssertTrue(row.appears())

        // A question that closes its own screen once left iOS 27 unable to open anything else.
        row.tapWhenThere()
        let edit = app.buttons["Edit"].firstMatch
        edit.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Edit Workout"].appears())
    }

    /// Removes a set, an exercise and the whole workout, each with a question, and checks that sheets still open.
    @MainActor
    func testQuestionsLeaveTheAppUsable() {
        let app = launchChalk(["-sample-data"])
        let start = app.buttons["Start Workout A"].firstMatch
        start.tapWhenThere()

        let options = app.buttons["Options for Barbell Squat"].firstMatch
        XCTAssertTrue(options.appears())
        app.buttons["Set 1, Working Set"].firstMatch.tapWhenThere()
        app.buttons["Delete Set"].firstMatch.tapWhenThere()
        confirm("Delete Set", in: app)
        options.tapWhenThere()
        app.buttons["Remove Exercise"].firstMatch.tapWhenThere()
        confirm("Remove Exercise", in: app)
        XCTAssertTrue(options.disappears())

        let workoutOptions = app.buttons["Workout Options"].firstMatch
        workoutOptions.tapWhenThere()
        app.buttons["Discard Workout"].firstMatch.tapWhenThere()
        confirm("Discard Workout", in: app)
        XCTAssertTrue(start.appears())

        app.buttons["New Routine"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.navigationBars["New Routine"].appears())
    }

    /// A weight as long as 176.37 once sent the layout into an endless loop at this size.
    @MainActor
    func testLongWeightsAtTheLargestTextSize() {
        let app = launchChalk([
            "-sample-data", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ])
        let start = app.buttons["Start Workout A"].firstMatch
        XCTAssertTrue(app.buttons["Start Empty Workout"].firstMatch.appears())
        app.reveal(start)
        start.tapWhenThere()
        // While the screen comes in, the list briefly has rows far down that it then drops again.
        app.textFields["Workout Title"].firstMatch.settle()
        let weight = app.textFields.matching(NSPredicate(format: "label BEGINSWITH 'Set 1, Weight'")).firstMatch
        app.reveal(weight)
        weight.tapWhenThere()
        XCTAssertTrue(app.buttons["Next"].firstMatch.appears())
    }

    @MainActor
    private func confirm(_ button: String, in app: XCUIApplication) {
        let answer = app.alerts.buttons[button].firstMatch
        XCTAssertTrue(answer.appears(), "\(button) was not asked")
        answer.tapWhenThere()
    }

    @MainActor
    private func exercise(_ name: String, in app: XCUIApplication) -> XCUIElement {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(row.appears(), "\(name) is not in the picker")
        return row
    }
}
