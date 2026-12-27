import XCTest

final class PlanSharingTests: ChalkUITestCase {
    @MainActor
    private func launch(_ extra: [String] = [], onboarded: Bool = true) -> XCUIApplication {
        launchChalk(["-open-plan-sample"] + extra, onboarded: onboarded)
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
        XCTAssertTrue(app.staticTexts["Shared Plan"].appears())
        XCTAssertTrue(app.buttons["Add Plan"].appears())
        keep("receive-light")
        app.swipeUp()
        keep("receive-light-scrolled")
        app.buttons["Add Plan"].tapWhenThere()
        XCTAssertTrue(app.staticTexts["Plan Added"].appears())
        keep("receive-added")
        app.buttons["Go to Home"].tapWhenThere()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Strong Start'")).firstMatch.appears())
        keep("receive-home")
    }

    @MainActor
    func testKnownPlanAsksBeforeReplacing() {
        let app = launch(["-have-plan-sample"])
        let replace = app.buttons["Replace"]
        XCTAssertTrue(replace.appears())
        XCTAssertTrue(app.buttons["Keep Both"].appears())
        keep("receive-known")
        replace.tapWhenThere()
        XCTAssertTrue(app.alerts.buttons["Replace Plan"].appears())
        keep("receive-replace-question")
        app.alerts.buttons["Replace Plan"].tapWhenThere()
        XCTAssertTrue(app.staticTexts["Plan Updated"].appears())
    }

    @MainActor
    func testFileWaitsForOnboarding() {
        let app = launch(onboarded: false)
        XCTAssertTrue(app.staticTexts["Welcome to Chalk"].appears())
        XCTAssertFalse(app.staticTexts["Shared Plan"].exists)
        app.buttons["Get Started"].tapWhenThere()
        XCTAssertTrue(app.buttons["Add Plan"].appears())
    }

    @MainActor
    func testShareSheetSaysWhatIsSent() {
        let app = launch(["-slow-plan-file"])
        app.buttons["Add Plan"].tapWhenThere()
        app.buttons["Go to Home"].tapWhenThere()
        let plan = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Strong Start")).firstMatch
        plan.tapWhenThere()
        let share = app.buttons["Share Plan"].firstMatch
        share.tapWhenThere()
        XCTAssertTrue(app.staticTexts["Your weights and history are not included."].appears())
        keep("share-sheet")
        // Below the fold of the half-height sheet on a small screen.
        let send = app.buttons["Send Plan File"].firstMatch
        if !(send.exists && send.isHittable) { app.swipeUp() }
        send.tapWhenThere()
        XCTAssertTrue(app.buttons["Preparing File…"].appears())
        keep("share-preparing")
        // The system's share sheet, with the file written under the plan's name.
        XCTAssertTrue(app.otherElements["ActivityListView"].appears())
        keep("share-system-sheet")
        // Once it is closed, the plan can be sent again.
        // A popover on iPad and the sheet since iOS 27.3 have no Close button, and close with a tap outside them.
        let close = app.buttons["Close"].firstMatch
        if UIDevice.current.userInterfaceIdiom == .pad {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5)).tap()
        } else if close.waitForExistence(timeout: 5) {
            close.tapWhenThere()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        }
        XCTAssertTrue(app.otherElements["ActivityListView"].disappears())
        send.tapWhenThere()
        XCTAssertTrue(app.otherElements["ActivityListView"].appears())
        // The next screen shows the file's name. iOS 18 does not open it for a UI test.
        guard #available(iOS 26, *) else { return }
        let save = app.descendants(matching: .any)["Save to Files"].firstMatch
        save.tapWhenThere()
        XCTAssertTrue(app.buttons["Save"].firstMatch.appears())
        keep("share-save-to-files")
    }
}
