import XCTest

final class PlanReviewTests: XCTestCase {
    private let due = "8 weeks in, 26 workouts done."

    @MainActor
    func testPlanReview() {
        walkThrough(named: "light")
    }

    @MainActor
    func testPlanReviewInDarkMode() {
        walkThrough(named: "dark", arguments: ["-appearance", "dark"])
    }

    @MainActor
    func testPlanReviewAtTheLargestTextSize() {
        walkThrough(named: "xxxl", arguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ])
    }

    @MainActor
    func testLaterKeepsTheOfferAndKeepGoingEndsIt() {
        let app = launch()
        offer(in: app).tap()
        let later = app.buttons["Later"].firstMatch
        XCTAssertTrue(later.waitForExistence(timeout: 5))
        later.tap()
        offer(in: app).tap()
        let keep = button(beginning: "Keep Going", in: app)
        reveal(keep, in: app)
        keep.tap()
        XCTAssertTrue(app.navigationBars["What’s Next?"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[due].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["What’s Next?"].exists)

        // Still there to be had from the plan's menu.
        openPlanMenu(in: app)
        app.buttons["Change Plan…"].firstMatch.tap()
        let close = app.buttons.matching(identifier: "Close").element(boundBy: 0)
        XCTAssertTrue(app.navigationBars["What’s Next?"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Later"].exists)
        XCTAssertTrue(close.exists)
        app.navigationBars["What’s Next?"].buttons["Close"].tap()
        XCTAssertTrue(app.navigationBars["What’s Next?"].waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testFreshenSavesTheChosenSwaps() {
        let app = launch()
        offer(in: app).tap()
        let freshen = button(beginning: "Freshen Exercises", in: app)
        reveal(freshen, in: app)
        freshen.tap()
        XCTAssertTrue(app.navigationBars["Freshen Exercises"].waitForExistence(timeout: 5))
        let swaps = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Swap '"))
        XCTAssertTrue(swaps.firstMatch.waitForExistence(timeout: 5))
        let kept = names(in: swaps.firstMatch.label)
        flip(swaps.firstMatch)
        XCTAssertEqual(swaps.firstMatch.value as? String, "0")
        let taken = names(in: swaps.element(boundBy: 1).label)
        picture("light-30-freshen-one-off", app)
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Freshen Exercises"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["What’s Next?"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[due].waitForNonExistence(timeout: 5))

        openPlan(in: app)
        let new = app.buttons[taken.new].firstMatch
        reveal(new, in: app)
        XCTAssertTrue(new.exists, "The swap was not made")
        let old = app.buttons[kept.old].firstMatch
        for _ in 0..<6 where !old.exists { app.swipeDown() }
        reveal(old, in: app)
        XCTAssertTrue(old.exists, "The swap that was turned off was made")
    }

    @MainActor
    func testNothingToSwapOffersNoRefresh() {
        let app = launch(sample: "-plan-review-main-lifts")
        offer(in: app).tap()
        let explanation = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'little to swap'")).firstMatch
        XCTAssertTrue(explanation.waitForExistence(timeout: 5))
        XCTAssertFalse(button(beginning: "Freshen Exercises", in: app).isHittable
            && button(beginning: "Freshen Exercises", in: app).isEnabled)
        picture("light-31-nothing-to-swap", app)
    }

    // MARK: -

    /// The offer on the card, the sheet, the swaps, then a change of focus from start to end.
    @MainActor
    private func walkThrough(named name: String, arguments: [String] = []) {
        let app = launch(arguments: arguments)
        let next = offer(in: app)
        picture("\(name)-20-card", app)
        next.tap()
        XCTAssertTrue(app.navigationBars["What’s Next?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Later"].firstMatch.exists)
        picture("\(name)-21-review", app)

        let freshen = button(beginning: "Freshen Exercises", in: app)
        reveal(freshen, in: app)
        picture("\(name)-22-choices", app)
        freshen.tap()
        XCTAssertTrue(app.navigationBars["Freshen Exercises"].waitForExistence(timeout: 5))
        picture("\(name)-23-freshen", app)
        app.navigationBars["Freshen Exercises"].buttons.firstMatch.tap()

        let change = button(beginning: "Change Focus", in: app)
        reveal(change, in: app)
        picture("\(name)-24-change-focus-row", app)
        change.tap()
        XCTAssertTrue(app.navigationBars["Change Focus"].waitForExistence(timeout: 5))
        picture("\(name)-25-questions", app)
        let hourglass = button(beginning: "Hourglass", in: app)
        reveal(hourglass, in: app)
        hourglass.tap()
        app.buttons["Show Plan"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Your Plan"].waitForExistence(timeout: 5))
        picture("\(name)-26-preview", app)
        app.buttons["Replace Plan"].firstMatch.tap()
        let confirm = app.alerts.buttons["Replace Plan"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        picture("\(name)-27-confirm", app)
        confirm.tap()

        XCTAssertTrue(app.navigationBars["Your Plan"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["What’s Next?"].waitForNonExistence(timeout: 5))
        let start = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Start Full Body' OR label BEGINSWITH 'Start Upper' OR label BEGINSWITH 'Start Lower' OR label BEGINSWITH 'Start Glutes'")).firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts[due].exists)
        let renamed = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Hourglass'")).firstMatch
        // The list is still where the offer was, which at large text sizes is below the plan's name.
        for _ in 0..<6 where !renamed.exists { app.swipeDown() }
        XCTAssertTrue(renamed.waitForExistence(timeout: 3), "The plan was not replaced")
        picture("\(name)-28-replaced", app)
    }

    @MainActor
    private func launch(sample: String = "-plan-review-sample", arguments: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-in-memory", "-skip-onboarding", sample] + arguments
        app.launch()
        XCTAssertTrue(app.buttons["Start Empty Workout"].firstMatch.waitForExistence(timeout: 20))
        return app
    }

    /// The button under the plan, scrolled into view.
    @MainActor
    private func offer(in app: XCUIApplication) -> XCUIElement {
        let next = app.buttons["What’s Next?"].firstMatch
        reveal(next, in: app)
        XCTAssertTrue(next.exists, "No review is offered")
        return next
    }

    @MainActor
    private func openPlan(in app: XCUIApplication) {
        let open = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Next: '")).firstMatch
        for _ in 0..<6 where !(open.exists && open.isHittable) { app.swipeDown() }
        open.tap()
        XCTAssertTrue(app.buttons["More"].firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    private func openPlanMenu(in app: XCUIApplication) {
        openPlan(in: app)
        app.buttons["More"].firstMatch.tap()
    }

    /// The old and new exercise from "Swap A for B".
    private func names(in label: String) -> (old: String, new: String) {
        let parts = String(label.dropFirst("Swap ".count)).components(separatedBy: " for ")
        return (parts.first ?? "", parts.last ?? "")
    }

    @MainActor
    private func button(beginning label: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
    }

    /// Taps the switch itself. The middle of a toggle row does nothing.
    @MainActor
    private func flip(_ toggle: XCUIElement) {
        let control = toggle.switches.firstMatch
        if control.exists {
            control.tap()
        } else {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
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
