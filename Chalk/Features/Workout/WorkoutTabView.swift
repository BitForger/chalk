import SwiftUI

struct WorkoutTabView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView("Workout", systemImage: "dumbbell")
                .navigationTitle("Workout")
        }
    }
}

#Preview(traits: .sampleData) {
    WorkoutTabView()
}
