import XCTest

final class OnboardingTests: ChalkUITestCase {
    @MainActor
    func testFirstLaunchLeadsToTheApp() {
        let app = launchChalk([], onboarded: false)

        XCTAssertTrue(app.staticTexts["Welcome to Chalk"].appears())
        let kilograms = app.buttons["Kilograms"]
        kilograms.tapWhenThere()
        XCTAssertTrue(kilograms.becomesSelected())
        let start = app.buttons["Get Started"]
        start.tapWhenThere()

        XCTAssertTrue(start.disappears())
        XCTAssertTrue(app.buttons["Build a Plan"].firstMatch.appears())
        app.openSettings()
        XCTAssertTrue(app.staticTexts["Kilograms"].firstMatch.appears())
    }
}
