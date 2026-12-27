import XCTest

final class HistoryFlowTests: ChalkUITestCase {
    @MainActor
    func testEditRepeatAndDelete() {
        let app = launchChalk(["-sample-data"])
        app.tab("History").tapWhenThere()

        let newest = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Workout B, '")).firstMatch
        newest.tapWhenThere()

        app.buttons["Edit"].firstMatch.tapWhenThere()
        let title = app.textFields["Title"].firstMatch
        title.tapWhenThere()
        title.typeWhenFocused(" Edited")
        app.buttons["Save"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.staticTexts["Workout B Edited"].firstMatch.appears())

        app.buttons["Repeat Workout"].firstMatch.tapWhenThere()
        app.buttons["Hide Workout"].firstMatch.tapWhenThere()

        // A second repeat must be refused while that workout is active.
        app.buttons["Repeat Workout"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.alerts.firstMatch.appears())
        app.alerts.buttons["OK"].tapWhenThere()

        app.buttons["More"].firstMatch.tapWhenThere()
        app.buttons["Delete Workout"].firstMatch.tapWhenThere()
        app.alerts.buttons["Delete Workout"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.navigationBars["History"].appears())
        XCTAssertTrue(app.buttons.matching(
            NSPredicate(format: "label CONTAINS 'Edited'")).firstMatch.disappears())
    }

    @MainActor
    func testMonthOpensTheWorkoutsOfADay() {
        let app = launchChalk(["-sample-data"])
        app.tab("History").tapWhenThere()
        app.buttons["Month"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.buttons["Month"].firstMatch.becomesSelected())

        // The newest day with a workout is chosen, and its workout shown below the month.
        let workout = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Workout B, '")).firstMatch
        app.reveal(workout)
        workout.tapWhenThere()
        XCTAssertTrue(app.buttons["Repeat Workout"].firstMatch.appears())
    }
}
