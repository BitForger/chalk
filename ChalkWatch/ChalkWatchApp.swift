import SwiftUI

@main
struct ChalkWatchApp: App {
    var body: some Scene {
        WindowGroup {
            ContentUnavailableView(
                "No Workout", systemImage: "dumbbell",
                description: Text("Start a workout on your iPhone."))
        }
    }
}
