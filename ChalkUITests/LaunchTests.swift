import XCTest

final class LaunchTests: ChalkUITestCase {
    @MainActor
    func testEveryTabOpens() {
        let app = launchChalk(["-sample-data"])
        for name in ["History", "Progress", "Exercises", "Home"] {
            let button = app.tab(name)
            XCTAssertTrue(button.appears(), "\(name) tab is missing")
            button.tapWhenThere()
            XCTAssertTrue(button.becomesSelected(), "\(name) tab did not open")
        }
        app.openSettings()
        // A button on iOS 18, a link since.
        let tip = app.descendants(matching: .any)["Tip the Developer"].firstMatch
        app.reveal(tip)
        XCTAssertTrue(tip.exists, "The link to Ko-fi is missing")
        app.navigationBars["Settings"].buttons["Done"].tapWhenThere()
        XCTAssertTrue(app.navigationBars["Settings"].disappears())
    }
}
