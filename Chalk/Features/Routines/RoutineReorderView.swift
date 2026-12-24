import ChalkCore
import SwiftUI

/// Drags the exercises of a draft into a new order.
struct RoutineReorderView: View {
    @Binding var draft: RoutineDraft
    @Environment(\.dismiss) private var dismiss
    @Environment(ExerciseLibrary.self) private var library

    var body: some View {
        NavigationStack {
            List {
                ForEach(draft.exercises) { exercise in
                    VStack(alignment: .leading, spacing: 4) {
                        // The name comes first because VoiceOver names the drag handle after it.
                        Text(library.definition(for: exercise.exerciseID)?.name ?? exercise.name)
                        if let number = draft.supersetNumber(of: exercise) { RoutineSupersetLabel(number: number) }
                    }
                }
                .onMove(perform: move)
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Reorder Exercises")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func move(from offsets: IndexSet, to destination: Int) {
        var order = draft.exercises.map(\.id)
        order.move(fromOffsets: offsets, toOffset: destination)
        draft.reorder(order)
    }
}
