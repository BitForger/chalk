import XCTest

final class LaunchTests: XCTestCase {
    @MainActor
    func testEveryTabOpens() {
        let app = launchChalk(["-sample-data"])
        for name in ["Home", "History", "Exercises", "Settings", "Workout"] {
            let button = app.tab(name)
            XCTAssertTrue(button.appears(), "\(name) tab is missing")
            button.tapWhenThere()
            XCTAssertTrue(button.becomesSelected(), "\(name) tab did not open")
        }
    }
}
