import XCTest

final class PartnerFlowTests: ChalkUITestCase {
    @MainActor
    func testAPartnersWorkoutCanOnlyBeRead() {
        let app = launchChalk(["-sample-data", "-sharing-sample"])
        app.tab("History").tapWhenThere()
        app.buttons["Training Partners"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Alex"].appears())

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Push, '")).firstMatch.tapWhenThere()
        XCTAssertTrue(app.staticTexts["Triceps Pushdown"].firstMatch.appears())
        for action in ["Edit", "Repeat Workout", "Delete Workout", "Save as Routine"] {
            XCTAssertFalse(app.buttons[action].firstMatch.exists, "A partner’s workout offers \(action)")
        }
    }

    @MainActor
    func testAnInvitationOpensThePartner() {
        let app = launchChalk(["-sample-data", "-sharing-sample", "-invitation-sample"])
        XCTAssertTrue(app.navigationBars["Robin"].appears())

        app.buttons["More"].firstMatch.tapWhenThere()
        app.buttons["Stop Following"].firstMatch.tapWhenThere()
        app.alerts.buttons["Stop Following"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.navigationBars["History"].appears())
    }
}
