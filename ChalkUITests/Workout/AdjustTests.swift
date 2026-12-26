import XCTest

final class AdjustTests: ChalkUITestCase {
    @MainActor
    func testGoLighterShortenAndUndo() {
        let app = start()
        let lighter = app.buttons["Go Lighter"].firstMatch
        XCTAssertTrue(lighter.appears())
        let third = app.buttons["Set 3 complete"].firstMatch
        picture("adjust", app)

        lighter.tapWhenThere()
        XCTAssertTrue(app.staticTexts["Lighter today"].appears())
        XCTAssertTrue(app.staticTexts["This won’t count against your progress."].appears())
        XCTAssertTrue(text(beginning: "2 sets taken out", in: app).appears())
        XCTAssertTrue(third.disappears())
        picture("lighter", app)
        lighter.tapWhenThere()
        XCTAssertTrue(app.staticTexts["Adjust Today"].appears())
        // On a small screen the set is below the edge, where the list doesn't have it yet.
        app.reveal(third)
        XCTAssertTrue(third.exists)
        app.reveal(lighter, looking: .up)

        chooseTime("20 Minutes", in: app)
        XCTAssertTrue(app.staticTexts["20 minutes"].appears())
        lighter.tapWhenThere()
        XCTAssertTrue(app.staticTexts["Lighter today · 20 minutes"].appears())
        picture("lighter-20", app)
        app.buttons["Undo"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.staticTexts["Adjust Today"].appears())

        chooseTime("15 Minutes", in: app)
        XCTAssertTrue(text(beginning: "1 set taken out", in: app).appears())
        picture("shortened", app)

        // Also in the workout's menu, for when the row has scrolled away.
        app.buttons["Workout Options"].firstMatch.tapWhenThere()
        app.buttons["Adjust Today"].firstMatch.tapWhenThere()
        app.buttons["Undo Adjustments"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.staticTexts["Adjust Today"].appears())
    }

    @MainActor
    func testCycleQuestionAnsweredLighter() {
        let app = start(["-cycle-sample", "period"])
        let question = app.staticTexts["Looks like you’re on your period. Want to go lighter today?"]
        XCTAssertTrue(question.appears())
        picture("period", app)
        app.buttons["Go Lighter"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.staticTexts["Lighter today"].appears())
        XCTAssertTrue(question.disappears())
        XCTAssertTrue(app.buttons["As Planned"].disappears())
    }

    @MainActor
    func testCycleQuestionAnsweredAsPlanned() {
        let app = start(["-cycle-sample", "soon"])
        let question = app.staticTexts["Your period may be due soon. How are you feeling?"]
        XCTAssertTrue(question.appears())
        picture("soon", app)
        app.buttons["As Planned"].firstMatch.tapWhenThere()
        XCTAssertTrue(question.disappears())
        XCTAssertTrue(app.staticTexts["Adjust Today"].appears())
        let third = app.buttons["Set 3 complete"].firstMatch
        app.reveal(third)
        XCTAssertTrue(third.exists)
    }

    /// Ticking a set takes the question away without moving the set that was ticked.
    @MainActor
    func testTickingASetQuietlyDropsTheQuestion() {
        let app = start(["-cycle-sample", "period"])
        let asPlanned = app.buttons["As Planned"].firstMatch
        XCTAssertTrue(asPlanned.appears())
        let tick = app.buttons["Set 1 complete"].firstMatch
        // A tap on a set at the edge of the screen would scroll the list, which looks like the set moved.
        app.reveal(tick)
        let before = tick.settledTop()
        tick.tapWhenThere()
        picture("ignored", app)
        allowNotifications()
        // On a small screen the rest bar covers the set.
        let skip = app.buttons["Skip rest"].firstMatch
        if skip.exists { skip.tapWhenThere() }
        XCTAssertTrue(tick.appears())
        XCTAssertEqual(tick.settledTop(), before, accuracy: 1)
        // Last, because on a small screen the question has scrolled away, and the list only has rows near the screen.
        app.reveal(app.buttons["Go Lighter"].firstMatch, looking: .up)
        XCTAssertTrue(app.staticTexts["Adjust Today"].appears())
        XCTAssertTrue(asPlanned.disappears())
    }

    /// Starts the sample plan's day.
    @MainActor
    private func start(_ arguments: [String] = []) -> XCUIApplication {
        let app = launchChalk(["-sample-plan"] + arguments)
        let start = app.buttons["Start Plan Day"].firstMatch
        XCTAssertTrue(start.appears())
        app.reveal(start)
        start.tapWhenThere()
        return app
    }

    @MainActor
    private func chooseTime(_ choice: String, in app: XCUIApplication) {
        app.buttons["Less Time"].firstMatch.tapWhenThere()
        let button = app.buttons[choice].firstMatch
        button.tapWhenThere()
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
