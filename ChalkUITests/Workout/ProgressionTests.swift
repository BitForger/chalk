import XCTest

final class ProgressionTests: ChalkUITestCase {
    @MainActor
    func testPlanAdviceAndSteadiness() {
        let app = journey()
        swapForAReplacement(app)
    }

    /// Avoids the squat, two sets in. The replacement gets the set that is left, and menus still open afterwards.
    @MainActor
    private func swapForAReplacement(_ app: XCUIApplication) {
        app.buttons["Avoid This Exercise…"].firstMatch.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Avoid Exercise"].appears())
        picture("avoid", app)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Front Barbell Squat'")).firstMatch.tapWhenThere()
        XCTAssertTrue(app.navigationBars["Avoid Exercise"].disappears())
        let advice = app.staticTexts["Pick a weight you could lift about 2 more times after your last rep."]
        app.reveal(advice)
        picture("swapped", app)
        let options = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Options for '")).firstMatch
        options.tapWhenThere()
        XCTAssertTrue(app.buttons["Remove Exercise"].firstMatch.appears())
    }

    /// Starts the sample plan's day, ticks the squat sets as suggested and answers the question that follows.
    @MainActor
    private func journey() -> XCUIApplication {
        let app = launchChalk(["-sample-plan"])
        let start = app.buttons["Start Plan Day"].firstMatch
        XCTAssertTrue(start.appears())
        app.reveal(start)
        start.tapWhenThere()

        let advice = app.staticTexts["Same again. Get it steady before adding more."]
        XCTAssertTrue(app.buttons["Finish"].firstMatch.appears())
        app.reveal(advice)
        XCTAssertTrue(advice.appears())
        picture("advice", app)

        let question = app.staticTexts["Did that feel steady?"]
        XCTAssertFalse(question.exists)
        for number in 1...3 {
            let tick = app.buttons["Set \(number) complete"].firstMatch
            app.reveal(tick)
            tick.tapWhenThere()
            if number == 1 { allowNotifications() }
        }
        app.reveal(question)
        XCTAssertTrue(question.appears())
        picture("question", app)
        let yes = app.buttons["Yes"].firstMatch
        app.reveal(yes)
        yes.tapWhenThere()
        XCTAssertTrue(yes.becomesSelected())
        picture("answered", app)

        // Unticking takes the question away again.
        let tick = app.buttons["Set 3 complete"].firstMatch
        app.reveal(tick, looking: .up)
        tick.tapWhenThere()
        XCTAssertTrue(question.disappears())

        // The rest bar leaves little room at large sizes, and a tap while the list still moves only stops it.
        let skip = app.buttons["Skip rest"].firstMatch
        if skip.exists { skip.tapWhenThere() }
        let options = app.buttons["Options for Barbell Squat"].firstMatch
        app.reveal(options, looking: .up)
        options.tapWhenThere()
        let avoid = app.buttons["Avoid This Exercise…"].firstMatch
        if !avoid.waitForExistence(timeout: 5) {
            // Either the menu is open and longer than the screen, or the tap did not open it.
            if app.buttons["Add Note"].firstMatch.exists { app.swipeUp() } else { options.tapWhenThere() }
        }
        XCTAssertTrue(avoid.appears())
        picture("menu", app)
        return app
    }

    @MainActor
    private func picture(_ name: String, _ app: XCUIApplication) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
