import ChalkCore
import SwiftUI

/// One finished workout. Push it onto a navigation stack.
struct WorkoutDetailView: View {
    let workout: Workout

    var body: some View {
        ContentUnavailableView("Coming Soon", systemImage: "hammer")
    }
}
