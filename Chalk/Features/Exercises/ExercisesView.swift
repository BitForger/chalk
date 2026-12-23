import SwiftUI

struct ExercisesView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView("Exercises", systemImage: "list.bullet")
                .navigationTitle("Exercises")
        }
    }
}

#Preview(traits: .sampleData) {
    ExercisesView()
}
