import XCTest

final class AdjustTests: XCTestCase {
    private static let largest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    @MainActor
    override func tearDown() async throws {
        XCUIDevice.shared.appearance = .light
    }

    @MainActor
    func testGoLighterShortenAndUndo() {
        let app = start()
        let lighter = app.buttons["Go Lighter"].firstMatch
        XCTAssertTrue(lighter.waitForExistence(timeout: 10))
        let third = app.buttons["Set 3 complete"].firstMatch
        picture("adjust", app)

        lighter.tap()
        XCTAssertTrue(app.staticTexts["Lighter today"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["This won’t count against your progress."].exists)
        XCTAssertTrue(text(beginning: "2 sets taken out", in: app).exists)
        XCTAssertTrue(third.waitForNonExistence(timeout: 5))
        picture("lighter", app)
        lighter.tap()
        XCTAssertTrue(app.staticTexts["Adjust Today"].waitForExistence(timeout: 5))
        XCTAssertTrue(third.waitForExistence(timeout: 5))

        chooseTime("20 Minutes", in: app)
        XCTAssertTrue(app.staticTexts["20 minutes"].waitForExistence(timeout: 5))
        lighter.tap()
        XCTAssertTrue(app.staticTexts["Lighter today · 20 minutes"].waitForExistence(timeout: 5))
        picture("lighter-20", app)
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Adjust Today"].waitForExistence(timeout: 5))

        chooseTime("15 Minutes", in: app)
        XCTAssertTrue(text(beginning: "1 set taken out", in: app).waitForExistence(timeout: 5))
        XCUIDevice.shared.appearance = .dark
        picture("shortened-dark", app)

        // Also in the workout's menu, for when the row has scrolled away.
        app.buttons["Workout Options"].firstMatch.tap()
        app.buttons["Adjust Today"].firstMatch.tap()
        app.buttons["Undo Adjustments"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Adjust Today"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testCycleQuestionAnsweredLighter() {
        let app = start(["-cycle-sample", "period"])
        let question = app.staticTexts["Looks like you’re on your period. Want to go lighter today?"]
        XCTAssertTrue(question.waitForExistence(timeout: 10))
        picture("period", app)
        app.buttons["Go Lighter"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Lighter today"].waitForExistence(timeout: 5))
        XCTAssertFalse(question.exists)
        XCTAssertFalse(app.buttons["As Planned"].exists)
    }

    @MainActor
    func testCycleQuestionAnsweredAsPlanned() {
        XCUIDevice.shared.appearance = .dark
        let app = start(["-cycle-sample", "soon"])
        let question = app.staticTexts["Your period may be due soon. How are you feeling?"]
        XCTAssertTrue(question.waitForExistence(timeout: 10))
        picture("soon-dark", app)
        app.buttons["As Planned"].firstMatch.tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Adjust Today"].exists)
        XCTAssertTrue(app.buttons["Set 3 complete"].firstMatch.exists)
    }

    /// Ticking a set takes the question away without moving the set that was ticked.
    @MainActor
    func testTickingASetQuietlyDropsTheQuestion() {
        let app = start(["-cycle-sample", "period"])
        XCTAssertTrue(app.buttons["As Planned"].firstMatch.waitForExistence(timeout: 10))
        let tick = app.buttons["Set 1 complete"].firstMatch
        let before = tick.frame.minY
        tick.tap()
        XCTAssertTrue(app.buttons["As Planned"].waitForNonExistence(timeout: 5))
        picture("ignored", app)
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        // On a small screen the rest bar covers the set.
        let skip = app.buttons["Skip rest"].firstMatch
        if skip.exists { skip.tap() }
        XCTAssertTrue(tick.waitForExistence(timeout: 5))
        XCTAssertEqual(tick.frame.minY, before, accuracy: 1)
    }

    @MainActor
    func testAtTheLargestTextSize() {
        let app = start(["-cycle-sample", "period"] + Self.largest)
        let lighter = app.buttons["Go Lighter"].firstMatch
        XCTAssertTrue(lighter.waitForExistence(timeout: 10))
        picture("period-largest", app)
        for _ in 0..<4 where !(lighter.isHittable && lighter.frame.maxY < app.frame.height * 0.75) {
            app.swipeUp(velocity: .slow)
        }
        picture("period-largest-buttons", app)
        lighter.tap()
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        picture("lighter-largest", app)
        for _ in 0..<4 where !(undo.isHittable && undo.frame.maxY < app.frame.height * 0.75) {
            app.swipeUp(velocity: .slow)
        }
        picture("lighter-largest-buttons", app)
    }

    /// Starts the sample plan's day.
    @MainActor
    private func start(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-in-memory", "-sample-plan", "-skip-onboarding"] + arguments
        app.launch()
        let start = app.buttons["Start Plan Day"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        for _ in 0..<6 where !start.isHittable { app.swipeUp() }
        start.tap()
        return app
    }

    @MainActor
    private func chooseTime(_ choice: String, in app: XCUIApplication) {
        app.buttons["Less Time"].firstMatch.tap()
        let button = app.buttons[choice].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
    }

    @MainActor
    private func text(beginning start: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    @MainActor
    private func picture(_ name: String, _ app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
