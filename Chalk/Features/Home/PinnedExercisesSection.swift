import ChalkCore
import SwiftUI

struct PinnedExercisesSection: View {
    let overview: TrainingOverview
    let columns: EqualColumns

    @Environment(AppSettings.self) private var settings
    @State private var isEditing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Pinned Exercises").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                if !settings.pinnedExerciseIDs.isEmpty {
                    Button("Edit", action: edit)
                        .frame(minHeight: 44)
                        .accessibilityLabel("Edit Pinned Exercises")
                }
            }
            if settings.pinnedExerciseIDs.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Keep an eye on your most important exercises.").foregroundStyle(.secondary)
                    Button("Pin Exercises", systemImage: "pin", action: edit).buttonStyle(.bordered)
                }
                .homeCardBackground()
            } else {
                columns {
                    ForEach(settings.pinnedExerciseIDs, id: \.self) { id in
                        PinnedExerciseCard(exerciseID: id, history: overview.exercises[id], overview: overview)
                    }
                }
            }
        }
        .padding(.top, 8)
        .sheet(isPresented: $isEditing) { PinnedExercisesEditor(overview: overview) }
    }

    private func edit() { isEditing = true }
}
