import XCTest

final class ExerciseFigureTests: ChalkUITestCase {
    @MainActor
    func testTheFigureShowsAndPauses() {
        let app = launchChalk([])
        open("Barbell Squat", in: app)

        let figure = app.buttons["How to do Barbell Squat"].firstMatch
        XCTAssertTrue(figure.appears())
        XCTAssertEqual(figure.value as? String, "Moving")
        XCTAssertTrue(changes(figure), "The figure does not move")
        figure.tap()
        XCTAssertTrue(figure.matches("value == 'Paused'"))
        XCTAssertFalse(changes(figure), "The figure moves while paused")
        figure.tap()
        XCTAssertTrue(figure.matches("value == 'Moving'"))
    }

    /// Whether the element looks different at any of a few moments, apart enough that the rests can't hide it.
    @MainActor
    private func changes(_ element: XCUIElement) -> Bool {
        // Lets the press and the symbol in the corner settle.
        sleep(1)
        let first = element.screenshot().pngRepresentation
        return (0..<3).contains { _ in
            usleep(700_000)
            return element.screenshot().pngRepresentation != first
        }
    }

    @MainActor
    func testAnExerciseWithoutAFigureStillHasItsSteps() {
        let app = launchChalk([])
        open("Atlas Stones", in: app)

        // Before scrolling, which would take a figure off the screen and out of the list.
        XCTAssertFalse(app.descendants(matching: .any)["How to do Atlas Stones"].exists)
        // Nobody has done it yet, so the page opens on how to do it.
        XCTAssertTrue(app.buttons["How To"].firstMatch.becomesSelected())
        let equipment = app.staticTexts["Equipment"].firstMatch
        app.reveal(equipment)
        XCTAssertTrue(equipment.exists)
    }

    @MainActor
    private func open(_ name: String, in app: XCUIApplication) {
        app.tab("Exercises").tapWhenThere()
        let search = app.searchFields.firstMatch
        search.tapWhenThere()
        search.typeWhenFocused(name)
        let row = app.buttons.matching(
            NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, name + ",")
        ).firstMatch
        row.tapWhenThere()
        // The figure, when there is one, is at the top of the screen that opens.
        XCTAssertTrue(app.navigationBars[name].appears())
    }
}
