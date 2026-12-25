import ChalkCore
import SwiftData
import SwiftUI

/// The suggested plan day by day, to adjust before saving.
struct PlanPreviewView: View {
    @Binding var proposal: PlanProposal
    /// The plan this one takes the place of, if any.
    var replacing: TrainingPlan?
    /// Closes the whole sheet.
    let onSaved: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.confirm) private var confirm
    @State private var swapping: PlanProposal.Exercise?
    @State private var isSaved = false
    @State private var error: (any Error)?
    @State private var replacement = ErrorThenAction()

    var body: some View {
        List {
            Section("Plan Name") {
                TextField("Plan Name", text: $proposal.name)
                    .font(.headline)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
            }
            if let shortfall = proposal.shortfall(avoiding: library.unsuggestedIDs) {
                Section {
                    Label(shortfall, systemImage: "info.circle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            ForEach($proposal.days) { $day in
                Section(day.name) {
                    ForEach(day.exercises) { exercise in
                        PlanPreviewRow(
                            exercise: exercise,
                            sets: Binding(
                                get: { exercise.sets },
                                set: { sets in
                                    guard let index = day.exercises.firstIndex(where: { $0.id == exercise.id }) else { return }
                                    day.exercises[index].sets = sets
                                }),
                            // A workout with nothing in it could not be started.
                            canRemove: day.exercises.count > 1,
                            onSwap: { swapping = exercise },
                            onRemove: { day.exercises.removeAll { $0.id == exercise.id } })
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Your Plan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(saveTitle, action: saveOrAsk)
                    .disabled(proposal.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .sheet(item: $swapping) { exercise in
            SwapExerciseSheet(
                exerciseID: exercise.exerciseID, equipment: proposal.request.equipment,
                excluded: excluded(with: exercise), footer: "Sets and reps stay the same."
            ) { swap(exercise, for: $0) }
        }
        .errorAlert($error)
        .errorAlert($replacement)
    }

    private var saveTitle: LocalizedStringKey { replacing == nil ? "Save Plan" : "Replace Plan" }

    private func saveOrAsk() {
        guard let replacing else { return save() }
        askToReplace(replacing)
    }

    private func askToReplace(_ replacing: TrainingPlan) {
        guard !replacing.wasDeleted else { return }
        confirm(
            Text("Replace “\(replacing.name)”?"),
            message: Text("Its workouts change to these. Workouts you’ve done stay in your history."),
            button: "Replace Plan", role: nil
        ) { replace(replacing) }
    }

    private func replace(_ plan: TrainingPlan) {
        replacement.attempt {
            try PlanStore(context: context).replace(plan, with: proposal) { library.definition(for: $0)?.name }
        } then: {
            onSaved()
        }
    }

    /// What the day already has.
    private func excluded(with exercise: PlanProposal.Exercise) -> Set<String> {
        let day = proposal.days.first { $0.exercises.contains { $0.id == exercise.id } }
        return Set(day?.exercises.map(\.exerciseID) ?? [])
    }

    private func swap(_ exercise: PlanProposal.Exercise, for definition: ExerciseDefinition) {
        for day in proposal.days.indices {
            guard let index = proposal.days[day].exercises.firstIndex(where: { $0.id == exercise.id }) else { continue }
            proposal.days[day].exercises[index].exerciseID = definition.id
        }
    }

    private func save() {
        // A second tap while the sheet closes would create the plan twice.
        guard !isSaved else { return }
        do {
            try PlanStore(context: context).create(proposal) { library.definition(for: $0)?.name }
            isSaved = true
            onSaved()
        } catch {
            self.error = error
        }
    }
}

/// One suggested exercise. The whole row opens its options.
private struct PlanPreviewRow: View {
    let exercise: PlanProposal.Exercise
    @Binding var sets: Int
    let canRemove: Bool
    let onSwap: () -> Void
    let onRemove: () -> Void

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.confirm) private var confirm

    private var name: String { library.definition(for: exercise.exerciseID)?.name ?? exercise.exerciseID }

    var body: some View {
        PlanOptionsRow {
            Button("Swap Exercise", systemImage: "arrow.left.arrow.right", action: onSwap)
            Picker("Sets", systemImage: "number", selection: $sets) {
                ForEach(1...6, id: \.self) { Text("^[\($0) set](inflect: true)").tag($0) }
            }
            .pickerStyle(.menu)
            if canRemove {
                Button("Remove", systemImage: "trash", role: .destructive, action: requestRemove)
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text("^[\(exercise.sets) set](inflect: true) · \(exercise.repsLower)–\(exercise.repsUpper) reps")
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            // Not a destructive role: that would remove the row before the user confirms.
            if canRemove {
                Button("Remove", systemImage: "trash", action: requestRemove).tint(.red)
            }
            Button("Swap", systemImage: "arrow.left.arrow.right", action: onSwap).tint(.indigo)
        }
    }

    private func requestRemove() {
        confirm(Text("Remove \(name)?"), button: "Remove Exercise", action: onRemove)
    }
}
