import XCTest

/// Long, because it only costs time when something is wrong. Xcode Cloud can be many times slower than a Mac.
private let patience: TimeInterval = 30

/// iOS asks about notifications only once.
@MainActor private var hasBeenAsked = false

extension XCUIElement {
    /// Whether the element is there, now or soon. Quicker than `waitForExistence`, which always takes a second.
    @MainActor
    func appears() -> Bool { exists || waitForExistence(timeout: patience) }

    /// Whether the element is gone, now or soon.
    @MainActor
    func disappears() -> Bool { !exists || waitForNonExistence(timeout: patience) }

    @MainActor
    func becomesSelected() -> Bool { isSelected || wait(for: \.isSelected, toEqual: true, timeout: patience) }

    /// Taps the element once it is there and has settled. `tap()` alone does not wait for SwiftUI's animations,
    /// and a screen that is still coming in ignores taps.
    @MainActor
    func tapWhenThere(file: StaticString = #filePath, line: UInt = #line) {
        settle(file: file, line: line)
        tap()
    }

    /// Waits until the element is there, can be tapped and has not moved for half a second.
    @MainActor
    func settle(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(appears(), "\(self) did not appear", file: file, line: line)
        var last = CGRect.null
        for attempt in 0..<40 {
            // It can go away for a moment while one screen takes the place of another.
            let now = exists ? frame : .null
            // iOS 18 never calls some menus hittable, so that alone must not hold things up for long.
            if !now.isNull, now == last, attempt > 5 || isHittable { return }
            last = now
            usleep(500_000)
        }
    }

    /// Types once the element has the keyboard, which moves to the next field a moment after it is asked to.
    @MainActor
    func typeWhenFocused(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(matches("hasKeyboardFocus == true"), "\(self) did not get the keyboard", file: file, line: line)
        let keyboard = XCUIApplication().keyboards.firstMatch
        let before = keyboard.exists ? keyboard.frame : .null
        typeText(text)
        // XCTest puts the keyboard away while it types. On iPad a sheet moves when it comes back, and a tap is lost.
        guard !before.isNull, !text.hasSuffix("\n") else { return }
        for _ in 0..<20 where !keyboard.exists || keyboard.frame != before { usleep(500_000) }
    }

    /// Whether the element fits the predicate, now or soon.
    @MainActor
    func matches(_ format: String, _ arguments: any CVarArg...) -> Bool {
        let predicate = withVaList(arguments) { NSPredicate(format: format, arguments: $0) }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: self)
        return XCTWaiter.wait(for: [expectation], timeout: patience) == .completed
    }

    /// Where the top of the element is once it has stopped moving.
    @MainActor
    func settledTop() -> CGFloat {
        settle()
        return frame.minY
    }
}

extension XCUIApplication {
    /// The button of a tab, on the page of the tab bar that has it. A small iPad only fits some of the tabs.
    @MainActor
    func tab(_ name: String) -> XCUIElement {
        // On iPhone a back button can have the name of a tab. iPad has no tab bar element.
        let inBar = tabBars.buttons[name].firstMatch
        if inBar.exists { return inBar }
        let tab = buttons[name].firstMatch
        for page in ["Next Page", "Previous Page"] {
            let turn = buttons[page].firstMatch
            // An 11-inch iPad also has the tabs of the hidden page, under this button, where a tap turns no page.
            guard turn.exists, !tab.exists || tab.frame.intersects(turn.frame) else { continue }
            turn.tapWhenThere()
            if tab.waitForExistence(timeout: 5) { tab.settle() }
        }
        return tab
    }

    /// Settings opens from the gear on Home.
    @MainActor
    func openSettings() {
        buttons["Settings"].firstMatch.tapWhenThere()
        XCTAssertTrue(navigationBars["Settings"].appears(), "Settings did not open")
    }

    /// Opens a new routine, from the plus on Home.
    @MainActor
    func openNewRoutine() {
        buttons["New"].firstMatch.tapWhenThere()
        buttons["New Routine"].firstMatch.tapWhenThere()
        XCTAssertTrue(navigationBars["New Routine"].appears(), "New Routine did not open")
    }

    /// Ends the rest that fills the screen after a set.
    @MainActor
    func endRest(starting set: String) {
        let start = buttons["Start \(set)"].firstMatch
        start.tapWhenThere()
        XCTAssertTrue(start.disappears(), "The rest did not end")
    }

    /// Taps the back button of the screen with this title.
    @MainActor
    func goBack(from title: String) {
        let bar = navigationBars[title]
        XCTAssertTrue(bar.appears(), "\(title) did not open")
        // iPhone Duo has it at the side of the screen, and only the other buttons in the bar.
        let back = buttons["BackButton"].firstMatch
        (back.exists ? back : bar.buttons.firstMatch).tapWhenThere()
    }
}

extension XCTestCase {
    /// Starts Chalk with a store of its own. The test stops at its first failure, since every later step would fail too.
    @MainActor
    func launchChalk(_ arguments: [String], onboarded: Bool = true) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        // Before every step XCTest waits for UIKit to say its animations have ended. Now and then it never does,
        // and then each step takes a minute until the test runs out of time. It also taps screens still coming in.
        app.launchArguments = ["-in-memory", "-ui-testing"] + (onboarded ? ["-skip-onboarding"] : []) + arguments
        if #unavailable(iOS 26) {
            // On iOS 18 XCTest logs so much from inside the app that the system cuts it off, and XCTest's own
            // handler for that crashes the app now and then. Without logging it never gets there.
            app.launchEnvironment["OS_ACTIVITY_MODE"] = "disable"
        }
        app.launch()
        return app
    }

    /// Answers the question about notifications, which the first rest on a new simulator brings up.
    /// Looks for it once per run, because being sure that it is not there takes time.
    @MainActor
    func allowNotifications() {
        guard !hasBeenAsked else { return }
        hasBeenAsked = true
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        guard allow.waitForExistence(timeout: 10) else { return }
        allow.tap()
        XCTAssertTrue(allow.disappears())
    }
}
