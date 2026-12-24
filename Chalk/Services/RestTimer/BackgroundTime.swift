import UIKit

/// Runs short work to its end even if the user leaves the app right after the tap that started it.
func withBackgroundTime(_ work: () async -> Void) async {
    let assertion = BackgroundAssertion()
    await work()
    assertion.end()
}

private final class BackgroundAssertion {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        id = UIApplication.shared.beginBackgroundTask { [weak self] in self?.end() }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
