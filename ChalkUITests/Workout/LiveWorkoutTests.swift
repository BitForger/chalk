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

        app.buttons["Finish"].firstMatch.tapWhenThere()
        let confirm = app.buttons["Finish Workout"].firstMatch
        confirm.tapWhenThere()
        XCTAssertTrue(app.staticTexts["Workout Saved"].appears())
        app.buttons["Done"].firstMatch.tapWhenThere()
        XCTAssertTrue(start.appears())
        XCTAssertFalse(app.buttons["Workout in Progress"].exists)

        app.tab("History").tapWhenThere()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Barbell Deadlift'")).firstMatch
        XCTAssertTrue(row.appears())

        // A question that closes its own screen once left iOS 27 unable to open anything else.
        row.tapWhenThere()
        let edit = app.buttons["Edit"].firstMatch
        edit.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Edit Workout"].appears())
    }

    /// The rest fills the screen, can be left to correct the set, and ends with the next set.
    @MainActor
    func testRestLeadsToTheNextSetAndBack() {
        let app = launchChalk(["-sample-data"])
        app.buttons["Start Workout A"].firstMatch.tapWhenThere()
        app.buttons["Set 1 complete"].firstMatch.tapWhenThere()
        allowNotifications()
        XCTAssertTrue(app.buttons["Start Set 2"].firstMatch.appears())
        XCTAssertEqual(app.buttons.matching(identifier: "Add 15 seconds").count, 1)
        XCTAssertFalse(app.buttons["Set 1 complete"].exists)

        app.buttons["Edit the last set"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.buttons["Set 1 complete"].firstMatch.becomesSelected())
        // The rest goes on meanwhile.
        XCTAssertTrue(app.buttons["Skip rest"].firstMatch.appears())
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Rest, '")).firstMatch.tapWhenThere()
        app.endRest(starting: "Set 2")
        XCTAssertTrue(app.buttons["Set 2 complete"].firstMatch.appears())
        XCTAssertFalse(app.buttons["Skip rest"].exists)
    }

    @MainActor
    func testDoingEverySetOffersToFinish() {
        let app = launchChalk(["-sample-data"])
        app.buttons["Start Empty Workout"].firstMatch.tapWhenThere()
        app.buttons["Add Exercises"].firstMatch.tapWhenThere()
        exercise("Barbell Squat", in: app).tapWhenThere()
        app.buttons["Add 1 Exercise"].firstMatch.tapWhenThere()
        // Takes over what was lifted last time.
        app.buttons["Set 1 complete"].firstMatch.tapWhenThere()
        allowNotifications()

        XCTAssertTrue(app.staticTexts["All Sets Done"].appears())
        app.buttons["Add Set to Barbell Squat"].firstMatch.tapWhenThere()
        // There is something to rest for again.
        app.endRest(starting: "Set 2")
        app.buttons["Set 2 complete"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.staticTexts["All Sets Done"].appears())
        app.buttons["Finish Workout"].firstMatch.tapWhenThere()
        confirm("Finish Workout", in: app, isCertain: false)
        XCTAssertTrue(app.staticTexts["Workout Saved"].appears())
    }

    @MainActor
    func testMuscleCardCountsSetsAndOpens() {
        let app = launchChalk(["-sample-data"])
        app.buttons["Start Workout A"].firstMatch.tapWhenThere()

        let tick = app.buttons["Set 1 complete"].firstMatch
        XCTAssertTrue(tick.appears())
        app.buttons["Up Next"].firstMatch.tapWhenThere()
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Muscles'")).firstMatch
        XCTAssertTrue(app.navigationBars.buttons["Close"].firstMatch.appears())
        app.reveal(card)
        // Each muscle is spoken with its own count, so the workout's count is the end of the label.
        let total = card.label.components(separatedBy: ", 0 of ").last ?? ""
        XCTAssertTrue(total.hasSuffix(" sets"), card.label)

        // The sets of the exercise being done can be ticked here too.
        // The screen behind the sheet has a button of the same name, but not in a list.
        let tickInSheet = app.collectionViews.buttons["Set 1 complete"].firstMatch
        app.reveal(tickInSheet, looking: .up)
        tickInSheet.tapWhenThere()
        allowNotifications()
        app.reveal(card)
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
        XCTAssertTrue(app.buttons["Set 3"].firstMatch.appears())
        options.tapWhenThere()
        app.buttons["Delete Set"].firstMatch.tapWhenThere()
        confirm("Delete Set", in: app)
        XCTAssertTrue(app.buttons["Set 3"].firstMatch.disappears())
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

    /// The same question from Up Next, which has to close before it can be asked.
    @MainActor
    func testDiscardingFromUpNext() {
        let app = launchChalk(["-sample-data"])
        let start = app.buttons["Start Workout A"].firstMatch
        start.tapWhenThere()
        app.buttons["Up Next"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.navigationBars.buttons["Close"].firstMatch.appears())
        let discard = app.buttons["Discard Workout"].firstMatch
        app.reveal(discard)
        discard.tapWhenThere()
        confirm("Discard Workout", in: app)
        XCTAssertTrue(start.appears())
        app.openNewRoutine()
    }

    @MainActor
    func testDeletingFromTheSummaryLeadsToTheStartScreen() {
        let app = finishWorkoutA()
        app.buttons["View Workout"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.buttons["Repeat Workout"].firstMatch.appears())
        app.buttons["More"].firstMatch.tapWhenThere()
        app.buttons["Delete Workout"].firstMatch.tapWhenThere()
        confirm("Delete Workout", in: app)

        XCTAssertTrue(app.buttons["Start Workout A"].firstMatch.appears())
        XCTAssertTrue(app.staticTexts["Workout Saved"].disappears())
        app.openNewRoutine()
    }

    @MainActor
    func testRepeatingFromTheSummaryShowsTheNewWorkout() {
        let app = finishWorkoutA()
        app.buttons["View Workout"].firstMatch.tapWhenThere()
        let again = app.buttons["Repeat Workout"].firstMatch
        again.tapWhenThere()

        XCTAssertTrue(app.buttons["Hide Workout"].firstMatch.appears())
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

        start.tapWhenThere()
        let hide = app.buttons["Hide Workout"].firstMatch
        XCTAssertTrue(hide.appears())
        app.buttons["Up Next"].firstMatch.tapWhenThere()
        let title = app.textFields["Workout Title"].firstMatch
        XCTAssertTrue(app.navigationBars.buttons["Close"].firstMatch.appears())
        app.reveal(title)
        title.tapWhenThere()
        // Return closes the keyboard, which would cover the button.
        title.typeWhenFocused(" with a very long title that cannot fit on one line\n")
        app.navigationBars.buttons["Close"].firstMatch.tapWhenThere()
        hide.tapWhenThere()

        for tab in ["Home", "History", "Progress", "Exercises"] {
            app.tab(tab).tapWhenThere()
            XCTAssertTrue(bar.appears(), "No running workout on \(tab)")
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = "Running workout on \(tab)"
            picture.lifetime = .keepAlways
            add(picture)
        }
        bar.tapWhenThere()
        XCTAssertTrue(hide.appears())

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Options for '")).firstMatch.tapWhenThere()
        app.buttons["Discard Workout"].firstMatch.tapWhenThere()
        confirm("Discard Workout", in: app)
        XCTAssertTrue(start.appears())
        app.tab("History").tapWhenThere()
        XCTAssertTrue(bar.disappears())
        // Not by subscript, which takes no label as long as this one.
        let same = app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
        XCTAssertTrue(same.appears())
        XCTAssertEqual(same.settledTop(), position, accuracy: 2)
    }

    /// The plates are for the set on screen, follow what is typed into it, and move on when it is ticked.
    @MainActor
    func testPlatesFollowTheSetOnScreen() {
        let app = launchChalk(["-sample-data", "-weightUnit", "pounds"])
        app.buttons["Start Workout A"].firstMatch.tapWhenThere()
        let plates = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plates, '")).firstMatch
        XCTAssertTrue(plates.appears())

        app.buttons["Set 2"].firstMatch.tapWhenThere()
        weight(ofSet: 2, in: app).tapWhenThere()
        weight(ofSet: 2, in: app).typeWhenFocused("225")
        app.buttons["Done"].firstMatch.tapWhenThere()
        XCTAssertTrue(plates.matches("label BEGINSWITH 'Plates, 225 '"), plates.label)

        app.buttons["Set 1"].firstMatch.tapWhenThere()
        weight(ofSet: 1, in: app).tapWhenThere()
        weight(ofSet: 1, in: app).typeWhenFocused("130")
        app.buttons["Done"].firstMatch.tapWhenThere()
        app.buttons["Increase, Weight in lb"].firstMatch.tapWhenThere()
        XCTAssertTrue(plates.matches("label BEGINSWITH 'Plates, 135 '"), plates.label)

        app.buttons["Set 1 complete"].firstMatch.tapWhenThere()
        allowNotifications()
        XCTAssertTrue(plates.matches("label BEGINSWITH 'Plates, 225 '"), plates.label)
        plates.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Plate Calculator"].appears())
    }

    /// Choosing another bar in one exercise's calculator leaves the other barbell exercises alone.
    @MainActor
    func testEveryExerciseKeepsItsOwnBar() {
        let app = launchChalk(["-sample-data", "-weightUnit", "pounds"])
        app.buttons["Start Workout A"].firstMatch.tapWhenThere()
        let plates = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plates, '")).firstMatch
        plates.tapWhenThere()
        barPicker(in: app).tapWhenThere()
        app.buttons["No Bar"].firstMatch.tapWhenThere()
        app.buttons["Done"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Plate Calculator"].disappears())

        app.buttons["Next Exercise"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.buttons["Options for Barbell Bench Press - Medium Grip"].firstMatch.appears())
        plates.tapWhenThere()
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
        let weight = weight(ofSet: 1, in: app)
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

    /// - Parameter isCertain: Off when nothing may be left to ask about.
    @MainActor
    private func confirm(_ button: String, in app: XCUIApplication, isCertain: Bool = true) {
        let answer = app.alerts.buttons[button].firstMatch
        if !isCertain, !answer.waitForExistence(timeout: 3) { return }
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
