import XCTest

final class HistoryFlowTests: XCTestCase {
    @MainActor
    func testEditRepeatAndDelete() {
        let app = XCUIApplication()
        app.launchArguments = ["-in-memory", "-sample-data", "-skip-onboarding"]
        app.launch()
        app.buttons["History"].firstMatch.tap()

        let newest = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Workout B, '")).firstMatch
        XCTAssertTrue(newest.waitForExistence(timeout: 20))
        newest.tap()

        app.buttons["Edit"].firstMatch.tap()
        let title = app.textFields["Title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        title.tap()
        title.typeText(" Edited")
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'Edited'")).firstMatch.waitForExistence(timeout: 10))

        app.buttons["Repeat Workout"].firstMatch.tap()
        let workoutTab = app.buttons["Workout"].firstMatch
        XCTAssertTrue(workoutTab.wait(for: \.isSelected, toEqual: true, timeout: 10))

        // A second repeat must be refused while that workout is active.
        // iPad has no tab bar element; on iPhone the back button is called History too.
        let tabBarButton = app.tabBars.buttons["History"].firstMatch
        (tabBarButton.exists ? tabBarButton : app.buttons["History"].firstMatch).tap()
        app.buttons["Repeat Workout"].firstMatch.tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 10))
        app.alerts.buttons["OK"].tap()

        let delete = app.buttons["Delete Workout"].firstMatch
        for _ in 0..<6 where !delete.isHittable { app.swipeUp() }
        let rowFrame = delete.frame
        delete.tap()
        let confirm = app.buttons.matching(identifier: "Delete Workout")
        XCTAssertTrue(confirm.element(boundBy: 1).waitForExistence(timeout: 10))
        confirm.allElementsBoundByIndex.first { $0.frame != rowFrame }?.tap()
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons.matching(
            NSPredicate(format: "label CONTAINS 'Edited'")).firstMatch.exists)
    }
}
