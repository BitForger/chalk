import XCTest

final class RoutineEditorTests: ChalkUITestCase {
    /// Neither looking something up in another app nor iOS closing Chalk may cost the user a routine they are
    /// putting together, with one exercise added and another only picked.
    @MainActor
    func testUnsavedRoutineSurvivesLeavingAndClosingTheApp() {
        let arguments = ["-sample-data", "-unsaved-routines", UUID().uuidString]
        var app = launchChalk(arguments)
        startRoutine(named: "Pull Day", in: app)
        pick("Barbell Deadlift", in: app)
        app.buttons["Add 1 Exercise"].firstMatch.tapWhenThere()
        app.buttons["Add Exercises"].firstMatch.tapWhenThere()
        pick("Barbell Squat", in: app)

        // Several times, because the first switch often went well when this was broken.
        for _ in 0..<4 { switchAppsAndBack(app) }
        XCTAssertTrue(app.buttons["Add 1 Exercise"].firstMatch.appears(), "The picked exercise is gone")

        // iOS closes apps in the background when it needs the memory.
        app.terminate()
        app = launchChalk(arguments)
        app.buttons["Add 1 Exercise"].firstMatch.tapWhenThere()
        XCTAssertEqual(app.textFields["Name"].firstMatch.value as? String, "Pull Day")
        XCTAssertTrue(label("Barbell Deadlift", in: app).appears())
        app.navigationBars["New Routine"].buttons["Save"].tapWhenThere()
        XCTAssertTrue(app.navigationBars["New Routine"].disappears())
        XCTAssertTrue(app.buttons["Pull Day, 2 exercises"].firstMatch.appears())

        // Once saved it must not come back.
        app.terminate()
        app = launchChalk(arguments)
        XCTAssertTrue(app.buttons["Start Empty Workout"].firstMatch.appears())
        XCTAssertFalse(app.navigationBars["New Routine"].waitForExistence(timeout: 3))
    }

    /// Exercises get the reps of the routine's goal, and another goal changes them only after asking.
    @MainActor
    func testGoalSetsTheRepRanges() {
        let app = launchChalk(["-sample-data", "-unsaved-routines", UUID().uuidString])
        startRoutine(named: "Push Day", in: app)
        pick("Barbell Squat", in: app)
        app.buttons["Add 1 Exercise"].firstMatch.tapWhenThere()
        XCTAssertTrue(reps("8", "12", in: app))

        choose("Get Stronger", in: app)
        app.buttons["Keep Them"].firstMatch.tapWhenThere()
        XCTAssertTrue(reps("8", "12", in: app))

        choose("Build Muscle", in: app)
        choose("Get Stronger", in: app)
        app.buttons["Change Rep Ranges"].firstMatch.tapWhenThere()
        XCTAssertTrue(reps("5", "8", in: app))
    }

    /// Whether the open exercise shows this rep range.
    @MainActor
    private func reps(_ lower: String, _ upper: String, in app: XCUIApplication) -> Bool {
        let shown = NSPredicate(format: "label == 'Minimum reps' AND value == %@", lower)
        guard app.textFields.matching(shown).firstMatch.appears() else { return false }
        return app.textFields["Maximum reps"].firstMatch.value as? String == upper
    }

    @MainActor
    private func choose(_ goal: String, in app: XCUIApplication) {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Goal'")).firstMatch.tapWhenThere()
        app.buttons[goal].firstMatch.tapWhenThere()
    }

    @MainActor
    private func startRoutine(named name: String, in app: XCUIApplication) {
        app.openNewRoutine()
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
