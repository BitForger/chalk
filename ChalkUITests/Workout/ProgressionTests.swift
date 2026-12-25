import XCTest

final class ProgressionTests: XCTestCase {
    @MainActor
    func testPlanAdviceAndSteadiness() {
        let app = journey(arguments: [])
        swapForAReplacement(app)
    }

    @MainActor
    func testPlanAdviceAtTheLargestTextSize() {
        journey(arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        // Only looked at: the test above goes on to use it.
    }

    /// Avoids the squat, two sets in. The replacement gets the set that is left, and menus still open afterwards.
    @MainActor
    private func swapForAReplacement(_ app: XCUIApplication) {
        app.buttons["Avoid This Exercise…"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Avoid Exercise"].waitForExistence(timeout: 5))
        picture("avoid", app)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Front Barbell Squat'")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Avoid Exercise"].waitForNonExistence(timeout: 5))
        let advice = app.staticTexts["Pick a weight you could lift about 2 more times after your last rep."]
        reveal(advice, in: app)
        picture("swapped", app)
        let options = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Options for '")).firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        options.tap()
        XCTAssertTrue(app.buttons["Remove Exercise"].firstMatch.waitForExistence(timeout: 5))
    }

    /// Starts the sample plan's day, ticks the squat sets as suggested and answers the question that follows.
    @MainActor
    @discardableResult
    private func journey(arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-in-memory", "-sample-plan", "-skip-onboarding"] + arguments
        app.launch()
        let start = app.buttons["Start Plan Day"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        for _ in 0..<6 where !start.isHittable { app.swipeUp() }
        start.tap()

        let advice = app.staticTexts["Same again. Get it steady before adding more."]
        XCTAssertTrue(advice.waitForExistence(timeout: 10))
        picture("advice", app)

        let question = app.staticTexts["Did that feel steady?"]
        XCTAssertFalse(question.exists)
        for number in 1...3 {
            let tick = app.buttons["Set \(number) complete"].firstMatch
            reveal(tick, in: app)
            tick.tap()
            let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
            if number == 1, allow.waitForExistence(timeout: 5) { allow.tap() }
        }
        reveal(question, in: app)
        picture("question", app)
        let yes = app.buttons["Yes"].firstMatch
        reveal(yes, in: app)
        yes.tap()
        XCTAssertTrue(yes.isSelected)
        picture("answered", app)

        // Unticking takes the question away again.
        let tick = app.buttons["Set 3 complete"].firstMatch
        for _ in 0..<8 where !tick.isHittable { app.swipeDown(velocity: .slow) }
        tick.tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: 5))

        // The rest bar leaves little room at large sizes, and a tap while the list still moves only stops it.
        let skip = app.buttons["Skip rest"].firstMatch
        if skip.exists { skip.tap() }
        let options = app.buttons["Options for Barbell Squat"].firstMatch
        for _ in 0..<10 where !options.isHittable { app.swipeDown(velocity: .slow) }
        options.tap()
        XCTAssertTrue(app.buttons["Avoid This Exercise…"].firstMatch.waitForExistence(timeout: 5))
        picture("menu", app)
        return app
    }

    /// Scrolls up until the element is clear of the bars at the bottom.
    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        let limit = app.frame.height * 0.75
        for _ in 0..<12 where !(element.exists && element.isHittable && element.frame.maxY < limit) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(element.exists)
    }

    @MainActor
    private func picture(_ name: String, _ app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
