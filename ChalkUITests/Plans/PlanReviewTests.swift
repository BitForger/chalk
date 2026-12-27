import XCTest

final class PlanReviewTests: ChalkUITestCase {
    private let due = "8 weeks in, 26 workouts done."

    @MainActor
    func testPlanReview() {
        walkThrough()
    }

    @MainActor
    func testLaterKeepsTheOfferAndKeepGoingEndsIt() {
        let app = launch()
        offer(in: app).tapWhenThere()
        let later = app.buttons["Later"].firstMatch
        later.tapWhenThere()
        offer(in: app).tapWhenThere()
        let keep = button(beginning: "Keep Going", in: app)
        app.reveal(keep)
        keep.tapWhenThere()
        XCTAssertTrue(app.navigationBars["What’s Next?"].disappears())
        XCTAssertTrue(app.staticTexts[due].disappears())
        XCTAssertTrue(app.buttons["What’s Next?"].disappears())

        // Still there to be had from the plan's menu.
        openPlanMenu(in: app)
        app.buttons["Change Plan…"].firstMatch.tapWhenThere()
        let close = app.buttons.matching(identifier: "Close").element(boundBy: 0)
        XCTAssertTrue(app.navigationBars["What’s Next?"].appears())
        XCTAssertFalse(app.buttons["Later"].exists)
        XCTAssertTrue(close.appears())
        app.navigationBars["What’s Next?"].buttons["Close"].tapWhenThere()
        XCTAssertTrue(app.navigationBars["What’s Next?"].disappears())
    }

    @MainActor
    func testFreshenSavesTheChosenSwaps() {
        let app = launch()
        offer(in: app).tapWhenThere()
        let freshen = button(beginning: "Freshen Exercises", in: app)
        app.reveal(freshen)
        freshen.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Freshen Exercises"].appears())
        let swaps = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Swap '"))
        XCTAssertTrue(swaps.firstMatch.appears())
        let kept = names(in: swaps.firstMatch.label)
        flip(swaps.firstMatch)
        XCTAssertTrue(swaps.firstMatch.matches("value == '0'"))
        let taken = names(in: swaps.element(boundBy: 1).label)
        picture("light-30-freshen-one-off", app)
        app.buttons["Save"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Freshen Exercises"].disappears())
        XCTAssertTrue(app.navigationBars["What’s Next?"].disappears())
        XCTAssertTrue(app.staticTexts[due].disappears())

        openPlan(in: app)
        let new = app.buttons[taken.new].firstMatch
        app.reveal(new)
        XCTAssertTrue(new.appears(), "The swap was not made")
        let old = app.buttons[kept.old].firstMatch
        app.reveal(old, looking: .up, atMost: 15)
        app.reveal(old)
        XCTAssertTrue(old.appears(), "The swap that was turned off was made")
    }

    @MainActor
    func testNothingToSwapOffersNoRefresh() {
        let app = launch(sample: "-plan-review-main-lifts")
        offer(in: app).tapWhenThere()
        let explanation = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'little to swap'")).firstMatch
        XCTAssertTrue(explanation.appears())
        XCTAssertFalse(button(beginning: "Freshen Exercises", in: app).isHittable
            && button(beginning: "Freshen Exercises", in: app).isEnabled)
        picture("light-31-nothing-to-swap", app)
    }

    // MARK: -

    /// The offer on the card, the sheet, the swaps, then a change of focus from start to end.
    @MainActor
    private func walkThrough() {
        let app = launch()
        let next = offer(in: app)
        picture("light-20-card", app)
        next.tapWhenThere()
        XCTAssertTrue(app.navigationBars["What’s Next?"].appears())
        XCTAssertTrue(app.buttons["Later"].firstMatch.appears())
        picture("light-21-review", app)

        let freshen = button(beginning: "Freshen Exercises", in: app)
        app.reveal(freshen)
        picture("light-22-choices", app)
        freshen.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Freshen Exercises"].appears())
        picture("light-23-freshen", app)
        app.goBack(from: "Freshen Exercises")

        let change = button(beginning: "Change Focus", in: app)
        app.reveal(change)
        picture("light-24-change-focus-row", app)
        change.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Change Focus"].appears())
        picture("light-25-questions", app)
        let hourglass = button(beginning: "Hourglass", in: app)
        app.reveal(hourglass)
        hourglass.tapWhenThere()
        app.buttons["Show Plan"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Your Plan"].appears())
        picture("light-26-preview", app)
        app.buttons["Replace Plan"].firstMatch.tapWhenThere()
        let confirm = app.alerts.buttons["Replace Plan"].firstMatch
        XCTAssertTrue(confirm.appears())
        picture("light-27-confirm", app)
        confirm.tapWhenThere()

        XCTAssertTrue(app.navigationBars["Your Plan"].disappears())
        XCTAssertTrue(app.navigationBars["What’s Next?"].disappears())
        let start = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Start Full Body' OR label BEGINSWITH 'Start Upper' OR label BEGINSWITH 'Start Lower' OR label BEGINSWITH 'Start Glutes'")).firstMatch
        XCTAssertTrue(start.appears())
        XCTAssertTrue(app.staticTexts[due].disappears())
        let renamed = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Hourglass'")).firstMatch
        // The list is still where the offer was, which at large text sizes is below the plan's name.
        app.reveal(renamed, looking: .up)
        XCTAssertTrue(renamed.appears(), "The plan was not replaced")
        picture("light-28-replaced", app)
    }

    @MainActor
    private func launch(sample: String = "-plan-review-sample") -> XCUIApplication {
        let app = launchChalk([sample])
        XCTAssertTrue(app.buttons["Start Empty Workout"].firstMatch.appears())
        return app
    }

    /// The button under the plan, scrolled into view.
    @MainActor
    private func offer(in app: XCUIApplication) -> XCUIElement {
        let next = app.buttons["What’s Next?"].firstMatch
        app.reveal(next)
        XCTAssertTrue(next.appears(), "No review is offered")
        return next
    }

    @MainActor
    private func openPlan(in app: XCUIApplication) {
        // The plan's card. The bar above the tabs begins with "Next" and opens the routine.
        let open = app.buttons.matching(NSPredicate(format: "label CONTAINS ', Next: '")).firstMatch
        app.reveal(open, looking: .up)
        open.tapWhenThere()
        XCTAssertTrue(app.buttons["More"].firstMatch.appears())
    }

    @MainActor
    private func openPlanMenu(in app: XCUIApplication) {
        openPlan(in: app)
        app.buttons["More"].firstMatch.tapWhenThere()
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
            control.tapWhenThere()
        } else {
            toggle.settle()
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
    }

    @MainActor
    private func picture(_ name: String, _ app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
