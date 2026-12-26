import XCTest

final class PlanSharingTests: ChalkUITestCase {
    /// Someone who gets Chalk to open a friend's plan sees the welcome first, and the plan is still there after it.
    @MainActor
    func testReceivedPlanWaitsForOnboardingThenIsAdded() {
        let app = launchChalk(["-open-plan-sample"], onboarded: false)
        XCTAssertTrue(app.staticTexts["Welcome to Chalk"].appears())
        XCTAssertFalse(app.staticTexts["Shared Plan"].exists)
        app.buttons["Skip"].tapWhenThere()

        app.buttons["Add Plan"].tapWhenThere()
        XCTAssertTrue(app.staticTexts["Plan Added"].appears())
        app.buttons["Go to Workout"].tapWhenThere()
        XCTAssertTrue(app.staticTexts["Strong Start"].firstMatch.appears())
    }
}
