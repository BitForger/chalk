import XCTest

final class PlanFlowTests: XCTestCase {
    @MainActor
    func testPlanFlow() {
        walkThrough(named: "light")
    }

    @MainActor
    func testPlanFlowInDarkMode() {
        // The app's own appearance setting, which launch arguments can fill in.
        walkThrough(named: "dark", arguments: ["-appearance", "dark"])
    }

    @MainActor
    func testPlanFlowAtTheLargestTextSize() {
        walkThrough(named: "xxxl", arguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ])
    }

    /// A short week says what it could not fit, and leaving an edited plan asks first.
    @MainActor
    func testShortPlanSaysWhatItLeavesOutAndAsksBeforeDiscarding() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-in-memory", "-sample-data", "-skip-onboarding"]
        app.launch()
        let build = app.buttons["Build a Plan"].firstMatch
        XCTAssertTrue(build.waitForExistence(timeout: 20))
        build.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Workout Length'")).firstMatch.tap()
        app.buttons["30 minutes"].firstMatch.tap()
        app.buttons["Show Plan"].firstMatch.tap()

        let shortfall = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'At 30 minutes'")).firstMatch
        XCTAssertTrue(shortfall.waitForExistence(timeout: 5))
        picture("light-17-shortfall", app)

        let planned = app.buttons.matching(NSPredicate(format: "label CONTAINS ' reps'")).firstMatch
        touch(planned)
        app.buttons["Remove"].firstMatch.tap()
        let remove = app.alerts.buttons["Remove Exercise"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        app.navigationBars["Your Plan"].buttons.firstMatch.tap()
        app.buttons["Cancel"].firstMatch.tap()
        let discard = app.alerts.buttons["Discard Plan"].firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
        XCTAssertTrue(build.waitForExistence(timeout: 5))
    }

    /// Builds a plan, changes it, does its first workout, avoids an exercise and deletes the plan.
    @MainActor
    private func walkThrough(named name: String, arguments: [String] = []) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-in-memory", "-sample-data", "-skip-onboarding"] + arguments
        app.launch()

        let build = app.buttons["Build a Plan"].firstMatch
        XCTAssertTrue(app.buttons["Start Empty Workout"].firstMatch.waitForExistence(timeout: 20))
        reveal(build, in: app)
        picture("\(name)-01-no-plan", app)
        build.tap()

        XCTAssertTrue(app.navigationBars["Build a Plan"].waitForExistence(timeout: 5))
        picture("\(name)-02-questions", app)
        let days = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Days per Week'")).firstMatch
        reveal(days, in: app)
        days.tap()
        app.buttons["4 days"].firstMatch.tap()
        let equipment = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Equipment'")).firstMatch
        reveal(equipment, in: app)
        equipment.tap()
        XCTAssertTrue(app.navigationBars["Equipment"].waitForExistence(timeout: 5))
        picture("\(name)-03-equipment", app)
        app.navigationBars["Equipment"].buttons.firstMatch.tap()
        app.buttons["Show Plan"].firstMatch.tap()

        XCTAssertTrue(app.navigationBars["Your Plan"].waitForExistence(timeout: 5))
        let planned = app.buttons.matching(NSPredicate(format: "label CONTAINS ' reps'")).firstMatch
        XCTAssertTrue(planned.waitForExistence(timeout: 5))
        picture("\(name)-04-preview", app)
        let before = planned.label
        touch(planned)
        app.buttons["Swap Exercise"].firstMatch.tap()
        let first = replacement(in: app)
        picture("\(name)-05-swap", app)
        first.tap()
        XCTAssertTrue(app.navigationBars["Your Plan"].waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "label != %@", before), evaluatedWith: planned)
        waitForExpectations(timeout: 5)
        app.buttons["Save Plan"].firstMatch.tap()

        let startFirst = app.buttons["Start Upper A"].firstMatch
        XCTAssertTrue(startFirst.waitForExistence(timeout: 5))
        reveal(startFirst, in: app)
        picture("\(name)-06-plan-on-workout-tab", app)
        startFirst.tap()

        let complete = app.buttons["Set 1 complete"].firstMatch
        reveal(complete, in: app)
        complete.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        // A set without a weight may be asked about first; typing reps and weight is not what is tested here.
        app.buttons["Finish"].firstMatch.tap()
        let finish = app.buttons["Finish Workout"].firstMatch
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        finish.tap()
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        reveal(done, in: app)
        done.tap()

        let startSecond = app.buttons["Start Lower A"].firstMatch
        XCTAssertTrue(startSecond.waitForExistence(timeout: 5), "The next workout did not move on")
        reveal(startSecond, in: app)
        picture("\(name)-07-next-advanced", app)

        let open = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Next: Lower A'")).firstMatch
        reveal(open, in: app)
        open.tap()
        XCTAssertTrue(app.navigationBars["Build Muscle"].waitForExistence(timeout: 5))
        picture("\(name)-08-plan", app)

        let exercise = app.buttons["Leg Press"].firstMatch
        reveal(exercise, in: app)
        picture("\(name)-09-plan-exercises", app)
        touch(exercise)
        app.buttons["Avoid Exercise…"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Avoid Exercise"].waitForExistence(timeout: 5))
        picture("\(name)-10-avoid", app)
        replacement(in: app).tap()
        XCTAssertTrue(app.navigationBars["Avoid Exercise"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Leg Press"].exists, "The avoided exercise is still in the plan")

        app.buttons["More"].firstMatch.tap()
        app.buttons["Delete Plan"].firstMatch.tap()
        let confirm = app.alerts.buttons["Delete Plan"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        picture("\(name)-11-delete", app)
        confirm.tap()
        XCTAssertTrue(build.waitForExistence(timeout: 5))
        XCTAssertFalse(startSecond.exists)

        app.buttons["Settings"].firstMatch.tap()
        let steps = app.buttons["Weight Steps"].firstMatch
        XCTAssertTrue(steps.waitForExistence(timeout: 5))
        picture("\(name)-12-settings", app)
        steps.tap()
        XCTAssertTrue(app.navigationBars["Weight Steps"].waitForExistence(timeout: 5))
        picture("\(name)-13-weight-steps", app)
        app.navigationBars["Weight Steps"].buttons.firstMatch.tap()
        let avoided = app.buttons["Avoided Exercises"].firstMatch
        reveal(avoided, in: app)
        avoided.tap()
        let again = app.buttons["Allow Leg Press"].firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 5))
        picture("\(name)-14-avoided", app)
        again.tap()
        XCTAssertTrue(app.staticTexts["No Avoided Exercises"].waitForExistence(timeout: 5))
        app.navigationBars["Avoided Exercises"].buttons.firstMatch.tap()
        XCTAssertTrue(steps.waitForExistence(timeout: 5))
        XCTAssertTrue(avoided.waitForNonExistence(timeout: 5))

        app.buttons["Exercises"].firstMatch.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Barbell Squat")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Barbell Squat,'")).firstMatch.tap()
        let avoid = app.buttons["Avoid This Exercise…"].firstMatch
        reveal(avoid, in: app)
        picture("\(name)-15-exercise", app)
        avoid.tap()
        let plain = app.buttons["Avoid Exercise"].firstMatch
        reveal(plain, in: app)
        picture("\(name)-16-avoid-without-plan", app)
        plain.tap()
        let allowAgain = app.buttons["Allow This Exercise Again"].firstMatch
        XCTAssertTrue(allowAgain.waitForExistence(timeout: 5))
        allowAgain.tap()
        XCTAssertTrue(avoid.waitForExistence(timeout: 5))
    }

    /// The first suggested replacement: an exercise row, which reads "Name, Muscle · Equipment".
    @MainActor
    private func replacement(in app: XCUIApplication) -> XCUIElement {
        let rows = app.buttons.matching(NSPredicate(format: "label CONTAINS ' · ' AND NOT label CONTAINS ' reps'"))
        _ = rows.firstMatch.waitForExistence(timeout: 5)
        // At large text sizes the rows start below the fold, and what is behind the sheet matches too.
        for _ in 0..<12 {
            if let row = rows.allElementsBoundByIndex.first(where: \.isHittable) { return row }
            app.swipeUp()
        }
        XCTFail("No replacement is offered")
        return rows.firstMatch
    }

    /// Taps where a finger would. On iOS 18 `tap()` misses some rows that open a menu.
    @MainActor
    private func touch(_ element: XCUIElement) {
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// Scrolls down until the element can be tapped.
    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        _ = element.waitForExistence(timeout: 3)
        for _ in 0..<12 where !(element.exists && element.isHittable) { app.swipeUp() }
    }

    @MainActor
    private func picture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
