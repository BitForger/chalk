import XCTest

final class LiveWorkoutTests: ChalkUITestCase {
    /// The main journey: pick exercises, log a set, finish, find it in History.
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

    @MainActor
    func testMuscleCardCountsSetsAndOpens() {
        let app = launchChalk(["-sample-data"])
        app.buttons["Start Workout A"].firstMatch.tapWhenThere()

        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Muscles'")).firstMatch
        XCTAssertTrue(card.appears())
        // Each muscle is spoken with its own count, so the workout's count is the end of the label.
        let total = card.label.components(separatedBy: ", 0 of ").last ?? ""
        XCTAssertTrue(total.hasSuffix(" sets"), card.label)

        app.buttons["Set 1 complete"].firstMatch.tapWhenThere()
        allowNotifications()
        XCTAssertTrue(card.matches("label ENDSWITH %@", ", 1 of \(total)"), card.label)

        card.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Muscles"].appears())
        app.navigationBars["Muscles"].buttons["Close"].tapWhenThere()
        XCTAssertTrue(app.navigationBars["Muscles"].disappears())
        XCTAssertTrue(card.appears())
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

    @MainActor
    func testDeletingFromTheSummaryLeadsToTheStartScreen() {
        let app = finishWorkoutA()
        app.buttons["View Workout"].firstMatch.tapWhenThere()
        let delete = app.buttons["Delete Workout"].firstMatch
        XCTAssertTrue(app.buttons["Repeat Workout"].firstMatch.appears())
        app.reveal(delete)
        delete.tapWhenThere()
        confirm("Delete Workout", in: app)

        XCTAssertTrue(app.buttons["Start Workout A"].firstMatch.appears())
        XCTAssertTrue(app.staticTexts["Workout Saved"].disappears())
        app.buttons["New Routine"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.navigationBars["New Routine"].appears())
    }

    @MainActor
    func testRepeatingFromTheSummaryShowsTheNewWorkout() {
        let app = finishWorkoutA()
        app.buttons["View Workout"].firstMatch.tapWhenThere()
        let again = app.buttons["Repeat Workout"].firstMatch
        again.tapWhenThere()

        XCTAssertTrue(app.buttons["Workout Options"].firstMatch.appears())
        XCTAssertTrue(app.buttons["BackButton"].disappears())
        XCTAssertTrue(again.disappears())
    }

    /// The bar shows on the other tabs only while a workout runs, and coming and going leaves those tabs as they were.
    @MainActor
    func testRunningWorkoutBarFollowsTheWorkout() {
        let app = launchChalk(["-sample-data"])
        let start = app.buttons["Start Workout A"].firstMatch
        XCTAssertTrue(start.appears())
        let bar = app.buttons["Workout in Progress"].firstMatch

        app.tab("History").tapWhenThere()
        let rows = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Workout '"))
        XCTAssertTrue(rows.firstMatch.appears())
        app.swipeUp()
        app.swipeUp()
        // On iPad the column's title settles higher the first time the tab comes back, with or without a workout.
        app.tab("Home").tapWhenThere()
        app.tab("History").tapWhenThere()
        let row = rows.allElementsBoundByIndex.first { $0.isHittable } ?? rows.firstMatch
        let label = row.label
        let position = row.settledTop()
        XCTAssertFalse(bar.exists)

        app.tab("Workout").tapWhenThere()
        start.tapWhenThere()
        XCTAssertTrue(app.buttons["Workout Options"].firstMatch.appears())
        XCTAssertTrue(bar.disappears())
        let title = app.textFields["Workout Title"].firstMatch
        title.tapWhenThere()
        // Return closes the keyboard, which would cover the tab bar.
        title.typeWhenFocused(" with a very long title that cannot fit on one line\n")

        for tab in ["Home", "History", "Exercises", "Settings"] {
            app.tab(tab).tapWhenThere()
            XCTAssertTrue(bar.appears(), "No running workout on \(tab)")
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = "Running workout on \(tab)"
            picture.lifetime = .keepAlways
            add(picture)
        }
        bar.tapWhenThere()
        XCTAssertTrue(app.buttons["Workout Options"].firstMatch.appears())

        app.buttons["Workout Options"].firstMatch.tapWhenThere()
        app.buttons["Discard Workout"].firstMatch.tapWhenThere()
        confirm("Discard Workout", in: app)
        XCTAssertTrue(start.appears())
        app.tab("History").tapWhenThere()
        XCTAssertTrue(bar.disappears())
        let same = app.buttons[label].firstMatch
        XCTAssertTrue(same.appears())
        XCTAssertEqual(same.settledTop(), position, accuracy: 2)
    }

    /// The plates are for the next set, follow what is typed into it, and move on when it is ticked.
    @MainActor
    func testPlatesFollowTheNextSet() {
        let app = launchChalk(["-sample-data"])
        app.buttons["Start Workout A"].firstMatch.tapWhenThere()
        let plates = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plates, '")).firstMatch
        XCTAssertTrue(plates.appears())
        let first = plates.label

        // Set 2 is not next yet, so its weight changes nothing.
        let second = app.textFields.matching(NSPredicate(format: "label BEGINSWITH 'Set 2, Weight'")).firstMatch
        app.reveal(second)
        second.tapWhenThere()
        second.typeWhenFocused("225")
        app.buttons["Done"].firstMatch.tapWhenThere()
        XCTAssertEqual(plates.label, first)

        let weight = app.textFields.matching(NSPredicate(format: "label BEGINSWITH 'Set 1, Weight'")).firstMatch
        weight.tapWhenThere()
        weight.typeWhenFocused("135")
        XCTAssertTrue(plates.matches("label BEGINSWITH 'Plates, 135 '"), plates.label)
        app.buttons["Done"].firstMatch.tapWhenThere()

        let row = plates.frame
        app.buttons["Set 1 complete"].firstMatch.tapWhenThere()
        allowNotifications()
        XCTAssertTrue(plates.matches("label BEGINSWITH 'Plates, 225 '"), plates.label)
        XCTAssertEqual(plates.settledTop(), row.minY, accuracy: 1)
        XCTAssertEqual(plates.frame.height, row.height, accuracy: 1)

        plates.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Plate Calculator"].appears())
    }

    /// Choosing another bar in one exercise's calculator leaves the other barbell exercises alone.
    @MainActor
    func testEveryExerciseKeepsItsOwnBar() {
        let app = launchChalk(["-sample-data", "-weightUnit", "pounds"])
        app.buttons["Start Workout A"].firstMatch.tapWhenThere()
        let rows = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plates, '"))
        app.reveal(rows.firstMatch)
        rows.firstMatch.tapWhenThere()
        barPicker(in: app).tapWhenThere()
        app.buttons["No Bar"].firstMatch.tapWhenThere()
        app.buttons["Done"].firstMatch.tapWhenThere()

        let bench = app.buttons["Barbell Bench Press - Medium Grip"].firstMatch
        app.reveal(bench)
        let below = rows.allElementsBoundByIndex.first { $0.frame.minY > bench.frame.minY }
        XCTAssertNotNil(below, "The bench press shows no plates")
        below?.tapWhenThere()
        let bar = barPicker(in: app)
        XCTAssertTrue(bar.appears())
        XCTAssertTrue(bar.label.contains("45 lb"), bar.label)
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
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// Launches, logs one set of the first routine and finishes, which leaves the summary showing.
    @MainActor
    private func finishWorkoutA() -> XCUIApplication {
        let app = launchChalk(["-sample-data"])
        let start = app.buttons["Start Workout A"].firstMatch
        start.tapWhenThere()
        let tick = app.buttons["Set 1 complete"].firstMatch
        tick.tapWhenThere()
        allowNotifications()
        app.buttons["Finish"].firstMatch.tapWhenThere()
        confirm("Finish Workout", in: app)
        XCTAssertTrue(app.buttons["View Workout"].firstMatch.appears())
        return app
    }

    /// The choice of bar in the plate calculator, once that is open.
    @MainActor
    private func barPicker(in app: XCUIApplication) -> XCUIElement {
        let calculator = app.navigationBars["Plate Calculator"]
        calculator.settle()
        // With the comma, or it also finds the barbell exercises behind the sheet.
        let bar = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Bar,'")).firstMatch
        // Below the fold of the half-height sheet on a small screen.
        if !(bar.exists && bar.isHittable) {
            // A swipe on the title is too short to always open the sheet all the way.
            calculator.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
                forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)),
                withVelocity: .default, thenHoldForDuration: 0.1)
        }
        return bar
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
