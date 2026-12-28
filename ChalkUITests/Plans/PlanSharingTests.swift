import XCTest

final class PlanSharingTests: ChalkUITestCase {
    /// Someone who gets Chalk to open a friend's plan sees the welcome first, and the plan is still there after it.
    @MainActor
    func testReceivedPlanWaitsForOnboardingThenIsAdded() {
        XCUIDevice.shared.appearance = .light
        let app = launchChalk(["-open-plan-sample"], onboarded: false)
        XCTAssertTrue(app.staticTexts["Welcome to Chalk"].appears())
        XCTAssertFalse(app.staticTexts["Shared Plan"].exists)
        app.buttons["Get Started"].tapWhenThere()

        XCTAssertTrue(app.buttons["Add Plan"].appears())
        // Onboarding is dark, and the plan opens while it fades out.
        XCTAssertGreaterThan(app.screenshot().image.brightness, 0.5, "The plan opened dark in light mode")
        app.buttons["Add Plan"].tapWhenThere()
        XCTAssertTrue(app.staticTexts["Plan Added"].appears())
        app.buttons["Go to Home"].tapWhenThere()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Strong Start'")).firstMatch.appears())
    }

    /// The button in the Quick Look preview, which Messages shows for a plan, opens such a link.
    @MainActor
    func testPlanOpensFromALink() throws {
        let app = launchChalk([])
        XCTAssertTrue(app.tabBars.buttons["Home"].appears())
        let plan = """
            openset_version: "1.4"
            type: program
            name: Linked Plan
            phases:
              - name: Linked Plan
                workouts:
                  - name: Day A
                    blocks:
                      - series:
                          - exercises:
                              - exercise_id: Barbell_Squat
                                sets:
                                  - reps: {type: fixed, value: 5}
            """
        let file = Data(plan.utf8).base64EncodedString()
        app.open(try XCTUnwrap(URL(string: "chalk://plan?file=\(file)")))

        XCTAssertTrue(app.staticTexts["Linked Plan"].appears())
        app.buttons["Add Plan"].tapWhenThere()
        XCTAssertTrue(app.staticTexts["Plan Added"].appears())
    }
}

private extension UIImage {
    /// The average of the whole picture, from 0 for black to 1 for white.
    var brightness: Double {
        var pixel: UInt8 = 0
        let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        context?.interpolationQuality = .medium
        if let cgImage { context?.draw(cgImage, in: CGRect(x: 0, y: 0, width: 1, height: 1)) }
        return Double(pixel) / 255
    }
}
