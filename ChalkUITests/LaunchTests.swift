import XCTest

final class LaunchTests: XCTestCase {
    @MainActor
    func testEveryTabOpens() {
        let app = XCUIApplication()
        app.launchArguments = ["-in-memory", "-sample-data", "-skip-onboarding"]
        app.launch()
        for name in ["Home", "History", "Exercises", "Settings", "Workout"] {
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 10), "\(name) tab is missing")
            button.tap()
            XCTAssertTrue(button.isSelected, "\(name) tab did not open")
        }
    }
}
