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

        // The deadlift was picked first, so it comes first.
        XCTAssertTrue(app.buttons["Options for Barbell Deadlift"].firstMatch.appears())
        app.buttons["Next Exercise"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.buttons["Options for Barbell Squat"].firstMatch.appears())
        app.buttons["Previous Exercise"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.buttons["Options for Barbell Deadlift"].firstMatch.appears())

        weight(ofSet: 1, in: app).tapWhenThere()
        weight(ofSet: 1, in: app).typeWhenFocused("102.5")
        app.buttons["Next"].firstMatch.tapWhenThere()
        app.textFields["Set 1, Reps"].firstMatch.typeWhenFocused("5")
        app.buttons["Done"].firstMatch.tapWhenThere()
        app.buttons["Set 1 complete"].firstMatch.tapWhenThere()

        // Completing a set starts the rest timer, which asks about notifications the first time.
        allowNotifications()
        XCTAssertTrue(text(containing: "102.5", in: app).appears())
        XCTAssertTrue(text(containing: "Barbell Squat", in: app).appears())
        XCTAssertTrue(app.buttons["Add 15 seconds"].firstMatch.appears())

        // Every tab opens and leads back to the running workout.
        app.buttons["Hide Workout"].firstMatch.tapWhenThere()
        let bar = app.buttons["Workout in Progress"].firstMatch
        for name in ["History", "Progress", "Exercises", "Home"] {
            let tab = app.tab(name)
            tab.tapWhenThere()
            XCTAssertTrue(tab.becomesSelected(), "\(name) tab did not open")
            XCTAssertTrue(bar.appears(), "No running workout on \(name)")
        }
        app.openSettings()
        app.navigationBars["Settings"].buttons["Done"].tapWhenThere()
        XCTAssertTrue(app.navigationBars["Settings"].disappears())
        bar.tapWhenThere()

        app.buttons["Finish"].firstMatch.tapWhenThere()
        let confirm = app.buttons["Finish Workout"].firstMatch
        confirm.tapWhenThere()
        XCTAssertTrue(app.staticTexts["Workout Saved"].appears())
        app.buttons["Done"].firstMatch.tapWhenThere()
        XCTAssertTrue(start.appears())
        XCTAssertFalse(bar.exists)

        app.tab("History").tapWhenThere()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Barbell Deadlift'")).firstMatch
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
        XCTAssertTrue(app.buttons["Set 3"].firstMatch.appears())
        // Chalk only asks about sets that hold a number of their own, not just a suggestion.
        let more = app.buttons["Increase, Reps"].firstMatch
        more.tapWhenThere()
        options.tapWhenThere()
        app.buttons["Delete Set"].firstMatch.tapWhenThere()
        confirm("Delete Set", in: app)
        XCTAssertTrue(app.buttons["Set 3"].firstMatch.disappears())
        more.tapWhenThere()
        options.tapWhenThere()
        app.buttons["Remove Exercise"].firstMatch.tapWhenThere()
        confirm("Remove Exercise", in: app)
        XCTAssertTrue(options.disappears())

        let others = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Options for '")).firstMatch
        others.tapWhenThere()
        app.buttons["Discard Workout"].firstMatch.tapWhenThere()
        confirm("Discard Workout", in: app)
        XCTAssertTrue(start.appears())
        app.openNewRoutine()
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
        let weight = weight(ofSet: 1, in: app)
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
    private func weight(ofSet number: Int, in app: XCUIApplication) -> XCUIElement {
        app.textFields.matching(NSPredicate(format: "label BEGINSWITH %@", "Set \(number), Weight")).firstMatch
    }

    @MainActor
    private func text(containing part: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    @MainActor
    private func exercise(_ name: String, in app: XCUIApplication) -> XCUIElement {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(row.appears(), "\(name) is not in the picker")
        return row
    }
}
