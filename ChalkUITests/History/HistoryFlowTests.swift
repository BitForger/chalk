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
        XCTAssertTrue(app.navigationBars.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'Edited'")).firstMatch.appears())

        app.buttons["Repeat Workout"].firstMatch.tapWhenThere()
        let workoutTab = app.tab("Workout")
        XCTAssertTrue(workoutTab.becomesSelected())

        // A second repeat must be refused while that workout is active.
        app.tab("History").tapWhenThere()
        app.buttons["Repeat Workout"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.alerts.firstMatch.appears())
        app.alerts.buttons["OK"].tapWhenThere()

        let delete = app.buttons["Delete Workout"].firstMatch
        app.reveal(delete)
        delete.tapWhenThere()
        app.alerts.buttons["Delete Workout"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.navigationBars["History"].appears())
        XCTAssertTrue(app.buttons.matching(
            NSPredicate(format: "label CONTAINS 'Edited'")).firstMatch.disappears())
    }
}
