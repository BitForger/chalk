import ChalkCore
import SwiftUI

/// Every set of the workout, to jump to one.
struct ExerciseListView: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let workout = model.workout {
            ScrollViewReader { proxy in
                List {
                    ForEach(workout.exercises) { exercise in
                        Section(exercise.name) {
                            if let message = exercise.advice?.message {
                                Text(message)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .listRowBackground(Color.clear)
                            }
                            ForEach(exercise.sets.enumerated().map { $0 }, id: \.element.id) { index, set in
                                Button {
                                    model.select(set.id)
                                    dismiss()
                                } label: {
                                    row(set, title: set.title(at: index, of: exercise.sets), exercise, workout.units)
                                }
                            }
                        }
                    }
                }
                .onAppear { proxy.scrollTo(model.selectedSetID, anchor: .center) }
            }
        }
    }

    private func row(
        _ set: WorkoutSnapshot.Set, title: String, _ exercise: WorkoutSnapshot.Exercise, _ units: DisplayUnits
    ) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(title)
                if let summary = set.suggested.summary(exercise.tracking, units) {
                    Text(summary).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if set.isCompleted {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint).accessibilityLabel("Completed")
            }
        }
    }
}
