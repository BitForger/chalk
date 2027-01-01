import XCTest

final class SyncFlowTests: ChalkUITestCase {
    /// Routines deleted on another device while a workout covers Home. Reading a deleted one once crashed iOS 18.
    @MainActor
    func testRoutinesDeletedElsewhereWhileHomeIsCovered() {
        let app = launchChalk(["-sample-data", "-sync-sample", "delete"])
        let routine = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Workout A, 3 exercises'")).firstMatch
        XCTAssertTrue(routine.appears())
        // The routine of that name also starts so, and ends with how many exercises it has.
        let recent = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Workout B, ' AND NOT label ENDSWITH 'exercises'")).firstMatch
        app.reveal(recent)
        recent.tapWhenThere()
        XCTAssertTrue(app.buttons["Repeat Workout"].firstMatch.appears())

        // The changes arrive when the app comes back.
        XCUIDevice.shared.press(.home)
        app.activate()

        XCTAssertTrue(app.staticTexts["Changed on Another Device"].firstMatch.appears())
        app.navigationBars.buttons.element(boundBy: 0).tapWhenThere()
        XCTAssertTrue(app.buttons["Start Empty Workout"].firstMatch.appears())
        XCTAssertTrue(routine.disappears())
    }
}
