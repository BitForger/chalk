import XCTest

final class PlanSharingTests: XCTestCase {
    @MainActor
    private func launch(_ extra: [String] = [], onboarded: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-in-memory", "-open-plan-sample"] + (onboarded ? ["-skip-onboarding"] : []) + extra
        app.launch()
        return app
    }

    @MainActor
    private func keep(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testReceivedPlanIsShownThenAdded() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Shared Plan"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Add Plan"].waitForExistence(timeout: 5))
        keep("receive-light")
        app.swipeUp()
        keep("receive-light-scrolled")
        app.buttons["Add Plan"].tap()
        XCTAssertTrue(app.staticTexts["Plan Added"].waitForExistence(timeout: 5))
        keep("receive-added")
        app.buttons["Go to Workout"].tap()
        XCTAssertTrue(app.staticTexts["Strong Start"].firstMatch.waitForExistence(timeout: 5))
        keep("receive-workout-tab")
    }

    @MainActor
    func testKnownPlanAsksBeforeReplacing() {
        let app = launch(["-have-plan-sample"])
        let replace = app.buttons["Replace"]
        XCTAssertTrue(replace.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Keep Both"].exists)
        keep("receive-known")
        replace.tap()
        XCTAssertTrue(app.alerts.buttons["Replace Plan"].waitForExistence(timeout: 5))
        keep("receive-replace-question")
        app.alerts.buttons["Replace Plan"].tap()
        XCTAssertTrue(app.staticTexts["Plan Updated"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testFileWaitsForOnboarding() {
        let app = launch(onboarded: false)
        XCTAssertTrue(app.staticTexts["Welcome to Chalk"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Shared Plan"].exists)
        app.buttons["Skip"].tap()
        XCTAssertTrue(app.buttons["Add Plan"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testShareSheetSaysWhatIsSent() {
        let app = launch()
        XCTAssertTrue(app.buttons["Add Plan"].waitForExistence(timeout: 10))
        app.buttons["Add Plan"].tap()
        app.buttons["Go to Workout"].tap()
        let plan = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Strong Start")).firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 5))
        plan.tap()
        let share = app.buttons["Share Plan"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        share.tap()
        XCTAssertTrue(app.staticTexts["Your weights and history are not included."].waitForExistence(timeout: 5))
        keep("share-sheet")
        // Below the fold of the half-height sheet on a small screen.
        let send = app.buttons["Send Plan File"].firstMatch
        if !(send.exists && send.isHittable) { app.swipeUp() }
        send.tap()
        // The system's share sheet, with the file written under the plan's name.
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 15))
        keep("share-system-sheet")
        // The next screen shows the file's name. iOS 18 does not open it for a UI test.
        guard #available(iOS 26, *) else { return }
        let save = app.descendants(matching: .any)["Save to Files"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(app.buttons["Save"].firstMatch.waitForExistence(timeout: 10))
        keep("share-save-to-files")
    }

    @MainActor
    func testReceivedPlanInDarkMode() {
        // The appearance setting, which launch arguments can stand in for.
        let app = launch(["-appearance", "dark"])
        XCTAssertTrue(app.buttons["Add Plan"].waitForExistence(timeout: 10))
        keep("receive-dark")
    }

    @MainActor
    func testReceivedPlanAtTheLargestTextSize() {
        let app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(app.staticTexts["Shared Plan"].waitForExistence(timeout: 10))
        keep("receive-xxxl-top")
        let add = app.buttons["Add Plan"]
        for _ in 0..<25 where !add.isHittable { app.swipeUp() }
        XCTAssertTrue(add.isHittable)
        keep("receive-xxxl-bottom")
        add.tap()
        XCTAssertTrue(app.staticTexts["Plan Added"].waitForExistence(timeout: 5))
        keep("receive-xxxl-added")
    }
}
