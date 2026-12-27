import XCTest

final class PlanReviewTests: ChalkUITestCase {
    private let due = "8 weeks in, 26 workouts done."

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

    // MARK: -

    @MainActor
    private func launch() -> XCUIApplication {
        let app = launchChalk(["-plan-review-sample"])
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
}
