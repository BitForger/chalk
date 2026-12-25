import XCTest

final class ExerciseFigureTests: XCTestCase {
    @MainActor
    func testTheFigureShowsAndPauses() {
        let app = launchChalk([])
        open("Barbell Squat", in: app)

        let figure = app.buttons["How to do Barbell Squat"].firstMatch
        XCTAssertTrue(figure.appears())
        XCTAssertEqual(figure.value as? String, "Moving")
        figure.tapWhenThere()
        XCTAssertTrue(figure.matches("value == 'Paused'"))
        figure.tapWhenThere()
        XCTAssertTrue(figure.matches("value == 'Moving'"))
    }

    @MainActor
    func testAnExerciseWithoutAFigureStillHasItsSteps() {
        let app = launchChalk([])
        open("Atlas Stones", in: app)

        let steps = app.staticTexts.matching(NSPredicate(format: "label ==[c] 'Instructions'")).firstMatch
        app.reveal(steps)
        XCTAssertTrue(steps.exists)
        XCTAssertFalse(app.descendants(matching: .any)["How to do Atlas Stones"].exists)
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
        XCTAssertTrue(app.navigationBars[name].appears())
    }
}
