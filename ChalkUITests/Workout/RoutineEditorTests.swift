import XCTest

final class RoutineEditorTests: ChalkUITestCase {
    /// Looking something up in another app must not cost the user a routine they are putting together.
    /// Several times, because the first switch often went well when this was broken.
    @MainActor
    func testUnsavedRoutineSurvivesSwitchingApps() {
        checkRoutineSurvives { app in
            for _ in 0..<4 { switchAppsAndBack(app) }
        }
    }

    @MainActor
    func testUnsavedRoutineSurvivesTurningThePhoneInAnotherApp() {
        addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        checkRoutineSurvives { app in
            XCUIDevice.shared.press(.home)
            XCUIDevice.shared.orientation = .landscapeLeft
            sleep(5)
            app.activate()
            sleep(2)
            XCUIDevice.shared.orientation = .portrait
        }
    }

    /// Leaves the app with one exercise added and another only picked.
    @MainActor
    private func checkRoutineSurvives(_ leaveAndReturn: (XCUIApplication) -> Void) {
        let app = launchChalk(["-sample-data"])
        startRoutine(named: "Pull Day", in: app)
        pick("Barbell Deadlift", in: app)
        app.buttons["Add 1 Exercise"].firstMatch.tapWhenThere()
        app.buttons["Add Exercises"].firstMatch.tapWhenThere()
        pick("Barbell Squat", in: app)
        leaveAndReturn(app)
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))

        let add = app.buttons["Add 1 Exercise"].firstMatch
        XCTAssertTrue(add.appears(), "The picked exercise is gone")
        add.tapWhenThere()
        XCTAssertEqual(app.textFields["Name"].firstMatch.value as? String, "Pull Day")
        XCTAssertTrue(label("Barbell Deadlift", in: app).appears())
    }

    /// iOS closes apps in the background when it needs the memory.
    @MainActor
    func testUnsavedRoutineSurvivesTheAppBeingClosed() {
        let arguments = ["-sample-data", "-unsaved-routines", UUID().uuidString]
        var app = launchChalk(arguments)
        startRoutine(named: "Pull Day", in: app)
        pick("Barbell Deadlift", in: app)
        app.buttons["Add 1 Exercise"].firstMatch.tapWhenThere()
        app.buttons["Add Exercises"].firstMatch.tapWhenThere()
        pick("Barbell Squat", in: app)
        app.terminate()

        app = launchChalk(arguments)
        app.buttons["Add 1 Exercise"].firstMatch.tapWhenThere()
        XCTAssertTrue(label("Barbell Deadlift", in: app).appears())
        app.navigationBars["New Routine"].buttons["Save"].tapWhenThere()
        XCTAssertTrue(app.navigationBars["New Routine"].disappears())
        XCTAssertTrue(app.buttons["Start Pull Day"].firstMatch.appears())

        // Once saved it must not come back.
        app.terminate()
        app = launchChalk(arguments)
        XCTAssertTrue(app.buttons["Start Empty Workout"].firstMatch.appears())
        XCTAssertFalse(app.navigationBars["New Routine"].waitForExistence(timeout: 3))

        // Nor once discarded.
        startRoutine(named: "Leg Day", in: app)
        // The editor behind the picker has a Cancel button too.
        app.navigationBars["Add Exercises"].buttons["Cancel"].tapWhenThere()
        XCTAssertTrue(app.navigationBars["Add Exercises"].disappears())
        app.navigationBars["New Routine"].buttons["Cancel"].tapWhenThere()
        app.buttons["Discard Changes"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.navigationBars["New Routine"].disappears())
        app.terminate()
        app = launchChalk(arguments)
        XCTAssertTrue(app.buttons["Start Empty Workout"].firstMatch.appears())
        XCTAssertFalse(app.navigationBars["New Routine"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func startRoutine(named name: String, in app: XCUIApplication) {
        let new = app.buttons["New Routine"].firstMatch
        app.reveal(new)
        new.tapWhenThere()
        let field = app.textFields["Name"].firstMatch
        XCTAssertTrue(field.appears())
        field.typeWhenFocused(name + "\n")
        app.buttons["Add Exercises"].firstMatch.tapWhenThere()
    }

    @MainActor
    private func pick(_ name: String, in app: XCUIApplication) {
        let search = app.searchFields.firstMatch
        search.tapWhenThere()
        search.typeWhenFocused(name)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch.tapWhenThere()
    }

    @MainActor
    private func label(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
    }

    @MainActor
    private func switchAppsAndBack(_ app: XCUIApplication) {
        let other = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        other.activate()
        XCTAssertTrue(other.wait(for: .runningForeground, timeout: 30))
        sleep(5)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
    }
}
