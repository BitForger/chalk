import XCTest

final class AdjustTests: ChalkUITestCase {
    @MainActor
    func testGoLighterShortenAndUndo() {
        let app = start()
        let lighter = app.buttons["Go Lighter"].firstMatch
        XCTAssertTrue(lighter.appears())
        let third = app.buttons["Set 3"].firstMatch
        picture("adjust", app)

        lighter.tapWhenThere()
        XCTAssertTrue(app.staticTexts["Lighter today"].appears())
        XCTAssertTrue(app.staticTexts["This won’t count against your progress."].appears())
        XCTAssertTrue(text(beginning: "2 sets taken out", in: app).appears())
        XCTAssertTrue(third.disappears())
        picture("lighter", app)
        lighter.tapWhenThere()
        XCTAssertTrue(app.staticTexts["Adjust Today"].appears())
        XCTAssertTrue(third.appears())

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

        // Also in Up Next, for once the first set is done.
        app.buttons["Up Next"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.buttons["Close"].firstMatch.appears())
        app.reveal(app.textFields["Workout Title"].firstMatch)
        // The one of the screen behind the sheet comes first.
        let undo = app.buttons.matching(identifier: "Undo")
        undo.element(boundBy: undo.count - 1).tapWhenThere()
        XCTAssertTrue(undo.firstMatch.disappears())
        app.buttons["Close"].firstMatch.tapWhenThere()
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
        let third = app.buttons["Set 3"].firstMatch
        XCTAssertTrue(third.appears())
    }

    /// Ticking a set takes the question away for good.
    @MainActor
    func testTickingASetQuietlyDropsTheQuestion() {
        let app = start(["-cycle-sample", "period"])
        let asPlanned = app.buttons["As Planned"].firstMatch
        XCTAssertTrue(asPlanned.appears())
        app.buttons["Set 1 complete"].firstMatch.tapWhenThere()
        allowNotifications()
        app.endRest(starting: "Set 2")
        XCTAssertTrue(app.buttons["Set 2 complete"].firstMatch.appears())
        XCTAssertFalse(asPlanned.exists)
        picture("ignored", app)

        app.buttons["Up Next"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.buttons["Close"].firstMatch.appears())
        app.reveal(app.buttons["Go Lighter"].firstMatch)
        XCTAssertTrue(app.staticTexts["Adjust Today"].appears())
        XCTAssertFalse(asPlanned.exists)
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
