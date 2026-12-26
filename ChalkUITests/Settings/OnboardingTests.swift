import XCTest

final class OnboardingTests: ChalkUITestCase {
    @MainActor
    func testFirstLaunchLeadsToTheApp() {
        let app = launchChalk([], onboarded: false)

        XCTAssertTrue(app.staticTexts["Welcome to Chalk"].appears())
        app.buttons["Continue"].tapWhenThere()
        let pounds = app.buttons["Pounds"]
        pounds.tapWhenThere()
        XCTAssertTrue(pounds.becomesSelected())
        app.buttons["Continue"].firstMatch.tapWhenThere()
        let start = app.buttons["Start Using Chalk"]
        start.tapWhenThere()

        XCTAssertTrue(start.disappears())
        let settings = app.tab("Settings")
        settings.tapWhenThere()
        XCTAssertTrue(app.staticTexts["Pounds"].firstMatch.appears())
    }
}
