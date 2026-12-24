import ChalkCore
import SwiftUI

enum ExerciseRoute: Hashable {
    case detail(String)
    case hidden
}

struct ExercisesView: View {
    @Environment(ExerciseLibrary.self) private var library
    @State private var path: [ExerciseRoute] = []
    @State private var filter = ExerciseFilter()
    @State private var newExercise: ExerciseDraft?

    var body: some View {
        NavigationStack(path: $path) {
            ExerciseList(filter: $filter) { name in
                newExercise = ExerciseDraft(name: name)
            } row: { exercise in
                NavigationLink(value: ExerciseRoute.detail(exercise.id)) {
                    ExerciseRow(exercise: exercise, isFavorite: library.isFavorite(exercise.id))
                }
            }
            .navigationTitle("Exercises")
            .navigationDestination(for: ExerciseRoute.self) { route in
                switch route {
                case .detail(let id): ExerciseDetailView(exerciseID: id)
                case .hidden: HiddenExercisesView()
                }
            }
            .toolbar {
                #if DEBUG
                if ExercisePickerDemo.isEnabled {
                    ToolbarItem(placement: .topBarLeading) { ExercisePickerDemo() }
                }
                #endif
                if library.all.contains(where: { library.isHidden($0.id) }) {
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink(value: ExerciseRoute.hidden) {
                            Label("Hidden Exercises", systemImage: "eye.slash")
                        }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("New Exercise", systemImage: "plus") { newExercise = ExerciseDraft() }
                }
            }
            .sheet(item: $newExercise) { draft in
                ExerciseEditorView(draft: draft) { path = [.detail($0.id)] }
            }
        }
    }
}

#Preview(traits: .sampleData) {
    ExercisesView()
}
