import ChalkCore
import SwiftUI

/// Full progress for a pinned exercise.
struct PinnedExerciseView: View {
    let exerciseID: String
    let loggedName: String?

    @Environment(ExerciseLibrary.self) private var library

    var body: some View {
        ScrollView {
            ExerciseProgressView(exerciseID: exerciseID).padding()
        }
        .navigationTitle(library.definition(for: exerciseID).name(orLogged: loggedName))
        .navigationBarTitleDisplayMode(.inline)
    }
}
