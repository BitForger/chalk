import HealthKit
import SwiftUI
import WatchKit

@main
struct ChalkWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchAppDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(delegate.model)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { delegate.model.didBecomeActive() } else { delegate.model.commitDraft() }
        }
    }
}

final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    let model = WatchModel()

    func applicationDidFinishLaunching() { model.launch() }

    /// The iPhone started a workout. The session must start right away, or the system may suspend the app.
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) { model.phoneAskedToRecord() }

    /// The system woke the app to receive something from the iPhone, such as the end of a workout.
    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        model.launch()
        Task {
            await model.finishWork()
            backgroundTasks.forEach { $0.setTaskCompletedWithSnapshot(false) }
        }
    }

    /// The app crashed during a workout. `launch()` looks for that session every time.
    func handleActiveWorkoutRecovery() { model.launch() }
}
