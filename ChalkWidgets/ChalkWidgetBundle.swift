import SwiftUI
import WidgetKit

@main
struct ChalkWidgetBundle: WidgetBundle {
    var body: some Widget {
        WeekWidget()
        WorkoutLiveActivity()
    }
}

/// Links handled by the app's `AppRouter`.
enum AppLink {
    static let workout = URL(string: "chalk://workout")!
    static let history = URL(string: "chalk://history")!
}
