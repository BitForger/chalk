import XCTest

final class PlanFlowTests: ChalkUITestCase {
    /// Builds a plan, does its first workout, sees the next one come up and deletes the plan.
    @MainActor
    func testBuildTrainAndDelete() {
        let app = launchChalk(["-sample-data"])
        let build = app.buttons["Build a Plan"].firstMatch
        app.reveal(build)
        build.tapWhenThere()

        let days = app.buttons["4 days"].firstMatch
        app.reveal(days)
        days.tapWhenThere()
        XCTAssertTrue(days.becomesSelected())
        // On iOS 18, scrolling from one of the answers once chose it as well.
        app.reveal(app.buttons["Pick Your Own…"].firstMatch)
        app.buttons["Show Plan"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Your Plan"].appears())
        app.buttons["Save Plan"].firstMatch.tapWhenThere()

        let startFirst = app.buttons["Start Upper A"].firstMatch
        XCTAssertTrue(startFirst.appears())
        app.reveal(startFirst)
        startFirst.tapWhenThere()
        let complete = app.buttons["Set 1 complete"].firstMatch
        app.reveal(complete)
        complete.tapWhenThere()
        allowNotifications()
        app.buttons["Finish"].firstMatch.tapWhenThere()
        app.buttons["Finish Workout"].firstMatch.tapWhenThere()
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.appears())
        app.reveal(done)
        done.tapWhenThere()

        let startSecond = app.buttons["Start Lower A"].firstMatch
        XCTAssertTrue(startSecond.appears(), "The next workout did not move on")

        let open = app.buttons.matching(NSPredicate(format: "label CONTAINS ', Next: Lower A'")).firstMatch
        app.reveal(open, looking: .up)
        open.tapWhenThere()
        app.buttons["More"].firstMatch.tapWhenThere()
        app.buttons["Delete Plan"].firstMatch.tapWhenThere()
        app.alerts.buttons["Delete Plan"].firstMatch.tapWhenThere()
        XCTAssertTrue(build.appears())
        XCTAssertTrue(startSecond.disappears())
    }
}
