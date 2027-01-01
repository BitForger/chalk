import XCTest

final class SyncFlowTests: ChalkUITestCase {
    @MainActor
    func testSyncTurnsOffAndOnWhileChalkRuns() {
        let app = launchChalk(["-sample-data", "-sync-sample", "on-disk"])
        app.openSettings()
        let row = app.buttons["iCloud Sync"].firstMatch
        app.reveal(row)
        row.tapWhenThere()

        func text(containing part: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
        }
        XCTAssertTrue(text(containing: "Up to Date").appears())
        // The row is a switch too, but only its knob takes the tap.
        let knob = app.switches["iCloud Sync"].switches.firstMatch
        knob.tapWhenThere()

        XCTAssertTrue(app.staticTexts["Off"].firstMatch.appears())
        knob.tapWhenThere()
        XCTAssertTrue(text(containing: "Up to Date").appears())

        // The screens read the store that was opened anew.
        app.navigationBars.buttons.element(boundBy: 0).tapWhenThere()
        app.buttons["Done"].firstMatch.tapWhenThere()
        let routine = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Workout A, 3 exercises'")).firstMatch
        routine.tapWhenThere()
        XCTAssertTrue(app.buttons["Start Workout A"].firstMatch.appears())
    }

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
