import ChalkCore
import SwiftUI

/// What a received plan holds, and the choice of how to add it.
struct PlanImportPreview: View {
    let file: PlanFile
    let days: [RoutineDraft]
    /// The name of the plan here that came from the same one.
    let existing: String?
    let onAdd: () -> Void
    let onReplace: () -> Void

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.confirm) private var confirm
    @Environment(\.dynamicTypeSize) private var typeSize

    private var avoided: Int {
        Set(days.flatMap(\.exercises).map(\.exerciseID)).filter(library.isAvoided).count
    }

    var body: some View {
        List {
            summary
            ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                Section(day.name) {
                    if !day.notes.isEmpty {
                        Text(day.notes)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(day.exercises) { exercise in
                        VStack(alignment: .leading, spacing: 6) {
                            RoutineExerciseSummary(exercise: exercise, supersetNumber: day.supersetNumber(of: exercise))
                            if library.isAvoided(exercise.exerciseID) {
                                // Not a `Label`, which would reserve a list's icon column.
                                HStack(spacing: 4) {
                                    Image(systemName: "hand.raised.fill").accessibilityHidden(true)
                                    Text("You avoid this exercise")
                                }
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.orange)
                            }
                        }
                    }
                }
            }
            // At the largest text sizes a bar would cover the plan, so the buttons end the list instead.
            if typeSize.isAccessibilitySize {
                Section { buttons }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !typeSize.isAccessibilitySize {
                buttons
                    .padding()
                    .background(.bar)
            }
        }
    }

    private var summary: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(file.name)
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("^[\(days.count) day](inflect: true) a week")
                    .font(.headline)
                if let request = file.request {
                    Text(request.goal.title)
                    Text("About \(request.minutesPerWorkout) minutes each")
                }
            }
            .accessibilityElement(children: .combine)
            if avoided > 0 {
                Label(
                    "This plan has ^[\(avoided) exercise](inflect: true) you avoid. You can swap after adding it.",
                    systemImage: "hand.raised.fill")
                    .font(.subheadline)
            }
            if let existing {
                Label(
                    "You already have this plan as “\(existing)”. Replace it, or keep both.",
                    systemImage: "doc.on.doc")
                    .font(.subheadline)
            }
        } footer: {
            Text("Weights aren’t included. You’ll find your starting weights in the first workout.")
        }
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            if existing == nil {
                Button(action: onAdd) { title("Add Plan") }
                    .buttonStyle(.borderedProminent)
            } else {
                Button(action: requestReplace) { title("Replace") }
                    .buttonStyle(.borderedProminent)
                Button(action: onAdd) { title("Keep Both") }
                    .buttonStyle(.bordered)
            }
        }
        .controlSize(.large)
    }

    private func title(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .fontWeight(.semibold)
            .frame(maxWidth: .infinity)
    }

    private func requestReplace() {
        confirm(
            Text("Replace “\(existing ?? "")”?"),
            message: Text("Changes you made to this plan are lost, including weights set in its routines. Your workout history is kept."),
            button: "Replace Plan", action: onReplace)
    }
}
