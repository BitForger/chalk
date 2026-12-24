import XCTest

final class OnboardingTests: XCTestCase {
    @MainActor
    func testFirstLaunchLeadsToTheApp() {
        let app = XCUIApplication()
        app.launchArguments = ["-in-memory"]
        app.launch()

        XCTAssertTrue(app.staticTexts["Welcome to Chalk"].waitForExistence(timeout: 10))
        app.buttons["Continue"].tap()
        let pounds = app.buttons["Pounds"]
        XCTAssertTrue(pounds.waitForExistence(timeout: 5))
        pounds.tap()
        XCTAssertTrue(pounds.isSelected)
        app.buttons["Continue"].firstMatch.tap()
        let start = app.buttons["Start Using Chalk"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()

        XCTAssertTrue(start.waitForNonExistence(timeout: 5))
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(app.staticTexts["Pounds"].firstMatch.waitForExistence(timeout: 5))
    }
}
