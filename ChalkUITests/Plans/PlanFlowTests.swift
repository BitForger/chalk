import XCTest

final class PlanFlowTests: XCTestCase {
    @MainActor
    func testPlanFlow() {
        walkThrough()
    }

    /// A short week says what it could not fit, and leaving an edited plan asks first.
    @MainActor
    func testShortPlanSaysWhatItLeavesOutAndAsksBeforeDiscarding() {
        let app = launchChalk(["-sample-data"])
        let build = app.buttons["Build a Plan"].firstMatch
        build.tapWhenThere()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Workout Length'")).firstMatch.tapWhenThere()
        app.buttons["30 minutes"].firstMatch.tapWhenThere()
        app.buttons["Show Plan"].firstMatch.tapWhenThere()

        let shortfall = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'At 30 minutes'")).firstMatch
        XCTAssertTrue(shortfall.appears())
        picture("light-17-shortfall", app)

        let planned = app.buttons.matching(NSPredicate(format: "label CONTAINS ' reps'")).firstMatch
        touch(planned)
        app.buttons["Remove"].firstMatch.tapWhenThere()
        let remove = app.alerts.buttons["Remove Exercise"].firstMatch
        remove.tapWhenThere()
        app.navigationBars["Your Plan"].buttons.firstMatch.tapWhenThere()
        app.buttons["Cancel"].firstMatch.tapWhenThere()
        let discard = app.alerts.buttons["Discard Plan"].firstMatch
        discard.tapWhenThere()
        XCTAssertTrue(build.appears())
    }

    /// Builds a plan, changes it, does its first workout, avoids an exercise and deletes the plan.
    @MainActor
    private func walkThrough() {
        let app = launchChalk(["-sample-data"])

        let build = app.buttons["Build a Plan"].firstMatch
        XCTAssertTrue(app.buttons["Start Empty Workout"].firstMatch.appears())
        app.reveal(build)
        picture("light-01-no-plan", app)
        build.tapWhenThere()

        XCTAssertTrue(app.navigationBars["Build a Plan"].appears())
        picture("light-02-questions", app)
        let days = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Days per Week'")).firstMatch
        app.reveal(days)
        days.tapWhenThere()
        app.buttons["4 days"].firstMatch.tapWhenThere()
        let equipment = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Equipment'")).firstMatch
        app.reveal(equipment)
        equipment.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Equipment"].appears())
        picture("light-03-equipment", app)
        app.navigationBars["Equipment"].buttons.firstMatch.tapWhenThere()
        app.buttons["Show Plan"].firstMatch.tapWhenThere()

        XCTAssertTrue(app.navigationBars["Your Plan"].appears())
        let planned = app.buttons.matching(NSPredicate(format: "label CONTAINS ' reps'")).firstMatch
        XCTAssertTrue(planned.appears())
        picture("light-04-preview", app)
        let before = planned.label
        touch(planned)
        app.buttons["Swap Exercise"].firstMatch.tapWhenThere()
        let first = replacement(in: app)
        picture("light-05-swap", app)
        first.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Your Plan"].appears())
        XCTAssertTrue(planned.matches("label != %@", before))
        app.buttons["Save Plan"].firstMatch.tapWhenThere()

        let startFirst = app.buttons["Start Upper A"].firstMatch
        XCTAssertTrue(startFirst.appears())
        app.reveal(startFirst)
        picture("light-06-plan-on-workout-tab", app)
        startFirst.tapWhenThere()

        let complete = app.buttons["Set 1 complete"].firstMatch
        app.reveal(complete)
        complete.tapWhenThere()
        allowNotifications()
        // A set without a weight may be asked about first; typing reps and weight is not what is tested here.
        app.buttons["Finish"].firstMatch.tapWhenThere()
        let finish = app.buttons["Finish Workout"].firstMatch
        finish.tapWhenThere()
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.appears())
        app.reveal(done)
        done.tapWhenThere()

        let startSecond = app.buttons["Start Lower A"].firstMatch
        XCTAssertTrue(startSecond.appears(), "The next workout did not move on")
        app.reveal(startSecond)
        picture("light-07-next-advanced", app)

        let open = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Next: Lower A'")).firstMatch
        app.reveal(open, looking: .up)
        open.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Build Muscle"].appears())
        picture("light-08-plan", app)

        let exercise = app.buttons["Leg Press"].firstMatch
        app.reveal(exercise)
        picture("light-09-plan-exercises", app)
        touch(exercise)
        app.buttons["Avoid Exercise…"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Avoid Exercise"].appears())
        picture("light-10-avoid", app)
        replacement(in: app).tapWhenThere()
        XCTAssertTrue(app.navigationBars["Avoid Exercise"].disappears())
        XCTAssertTrue(app.buttons["Leg Press"].disappears(), "The avoided exercise is still in the plan")

        app.buttons["More"].firstMatch.tapWhenThere()
        app.buttons["Delete Plan"].firstMatch.tapWhenThere()
        let confirm = app.alerts.buttons["Delete Plan"].firstMatch
        XCTAssertTrue(confirm.appears())
        picture("light-11-delete", app)
        confirm.tapWhenThere()
        XCTAssertTrue(build.appears())
        XCTAssertTrue(startSecond.disappears())

        app.tab("Settings").tapWhenThere()
        let steps = app.buttons["Weight Steps"].firstMatch
        app.reveal(steps)
        XCTAssertTrue(steps.appears())
        picture("light-12-settings", app)
        steps.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Weight Steps"].appears())
        picture("light-13-weight-steps", app)
        app.navigationBars["Weight Steps"].buttons.firstMatch.tapWhenThere()
        let avoided = app.buttons["Avoided Exercises"].firstMatch
        app.reveal(avoided)
        avoided.tapWhenThere()
        let again = app.buttons["Allow Leg Press"].firstMatch
        XCTAssertTrue(again.appears())
        picture("light-14-avoided", app)
        again.tapWhenThere()
        XCTAssertTrue(app.staticTexts["No Avoided Exercises"].appears())
        app.navigationBars["Avoided Exercises"].buttons.firstMatch.tapWhenThere()
        XCTAssertTrue(steps.appears())
        XCTAssertTrue(avoided.disappears())

        app.tab("Exercises").tapWhenThere()
        let search = app.searchFields.firstMatch
        search.tapWhenThere()
        search.typeWhenFocused("Barbell Squat")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Barbell Squat,'")).firstMatch.tapWhenThere()
        let avoid = app.buttons["Avoid This Exercise…"].firstMatch
        app.reveal(avoid)
        picture("light-15-exercise", app)
        avoid.tapWhenThere()
        let plain = app.buttons["Avoid Exercise"].firstMatch
        app.reveal(plain)
        picture("light-16-avoid-without-plan", app)
        plain.tapWhenThere()
        let allowAgain = app.buttons["Allow This Exercise Again"].firstMatch
        allowAgain.tapWhenThere()
        XCTAssertTrue(avoid.appears())
    }

    /// The first suggested replacement: an exercise row, which reads "Name, Muscle · Equipment".
    @MainActor
    private func replacement(in app: XCUIApplication) -> XCUIElement {
        let rows = app.buttons.matching(NSPredicate(format: "label CONTAINS ' · ' AND NOT label CONTAINS ' reps'"))
        _ = rows.firstMatch.appears()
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
        element.settle()
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    @MainActor
    private func picture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
