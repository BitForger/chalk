import XCTest

/// Says in every failure which device it was on and what was on the screen. The check on GitHub shows that text,
/// so most failures on Xcode Cloud can be understood without its report.
class ChalkUITestCase: XCTestCase {
    override func record(_ issue: XCTIssue) {
        var issue = issue
        let scene = MainActor.assumeIsolated { Self.scene() }
        issue.compactDescription += " [\(scene)]"
        super.record(issue)
    }

    @MainActor
    private static func scene() -> String {
        let device = UIDevice.current
        let name = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? device.model
        let app = XCUIApplication()
        // Asking for elements of an app that is not running would fail again.
        guard app.state == .runningForeground, let screen = try? app.snapshot() else {
            return "\(name), iOS \(device.systemVersion), Chalk is not in front"
        }
        var bars: [String] = [], buttons: [String] = []
        func visit(_ element: any XCUIElementSnapshot) {
            switch element.elementType {
            case .navigationBar, .alert, .sheet:
                bars.append(element.identifier.isEmpty ? element.label : element.identifier)
            case .button where !element.label.isEmpty: buttons.append(element.label)
            default: break
            }
            element.children.forEach(visit)
        }
        visit(screen)
        return "\(name), iOS \(device.systemVersion). Screens: \(bars.joined(separator: " > ")). "
            + "Buttons: \(buttons.prefix(25).joined(separator: ", "))"
    }
}
