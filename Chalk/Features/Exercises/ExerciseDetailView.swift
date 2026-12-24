import ChalkCore
import SwiftData
import SwiftUI

/// One exercise. Push it onto a navigation stack.
struct ExerciseDetailView: View {
    let exerciseID: String

    @Environment(ExerciseLibrary.self) private var library
    /// Keeps the screen filled in while it closes after deleting.
    @State private var deleted: ExerciseDefinition?

    var body: some View {
        if let exercise = library.definition(for: exerciseID) ?? deleted {
            ExerciseDetailContent(exercise: exercise, deleted: $deleted)
        } else {
            MissingExerciseView(exerciseID: exerciseID)
        }
    }
}

private struct ExerciseDetailContent: View {
    let exercise: ExerciseDefinition
    @Binding var deleted: ExerciseDefinition?

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var editing: ExerciseDraft?
    @State private var isConfirmingDelete = false
    @State private var error: (any Error)?

    var body: some View {
        List {
            Section {
                Text(exercise.name)
                    .font(.title2)
                    .bold()
                    .accessibilityAddTraits(.isHeader)
                if !exercise.primaryMuscles.isEmpty {
                    LabeledContent("Primary Muscles", value: exercise.primaryMuscles.muscleNames)
                }
                if !exercise.secondaryMuscles.isEmpty {
                    LabeledContent("Secondary Muscles", value: exercise.secondaryMuscles.muscleNames)
                }
                LabeledContent("Equipment", value: exercise.equipment.name)
                LabeledContent("Tracks", value: exercise.tracking.exerciseTrackingTitle)
            }
            if library.isHidden(exercise.id) {
                Section {
                    Button("Unhide Exercise", systemImage: "eye") { setHidden(false) }
                } footer: {
                    Text("This exercise is hidden from the exercise list.")
                }
            }
            Section("Progress") {
                ExerciseProgressView(exerciseID: exercise.id)
            }
            Section("Note") {
                ExerciseNoteField(exerciseID: exercise.id, error: $error)
            }
            Section {
                ExerciseRestPicker(exerciseID: exercise.id, error: $error)
            }
            if !exercise.steps.isEmpty {
                Section("Instructions") {
                    ForEach(Array(exercise.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(index + 1).")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Text(step)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                let isFavorite = library.isFavorite(exercise.id)
                Button(
                    isFavorite ? "Remove Favorite" : "Favorite", systemImage: isFavorite ? "heart.fill" : "heart"
                ) {
                    perform { try library.setFavorite(!isFavorite, for: exercise.id) }
                }
                .tint(.pink)
            }
            ToolbarItem(placement: .topBarTrailing) { moreMenu }
        }
        .sheet(item: $editing) { ExerciseEditorView(draft: $0) }
        .errorAlert($error)
    }

    private var moreMenu: some View {
        Menu("More", systemImage: "ellipsis.circle") {
            if exercise.isCustom {
                Button("Edit", systemImage: "pencil") { editing = ExerciseDraft(editing: exercise) }
            }
            if library.isHidden(exercise.id) {
                Button("Unhide", systemImage: "eye") { setHidden(false) }
            } else {
                Button("Hide", systemImage: "eye.slash") { setHidden(true) }
            }
            if exercise.isCustom {
                Button("Delete", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
            }
        }
        .confirmationDialog(
            "Delete “\(exercise.name)”?", isPresented: $isConfirmingDelete, titleVisibility: .visible
        ) {
            Button("Delete Exercise", role: .destructive, action: delete)
        } message: {
            Text("Workouts you logged with it keep their sets.")
        }
    }

    private func setHidden(_ value: Bool) {
        perform { try library.setHidden(value, for: exercise.id) }
    }

    private func delete() {
        perform {
            deleted = exercise
            do {
                try library.deleteCustom(exercise.id)
            } catch {
                deleted = nil
                throw error
            }
            dismiss()
        }
    }

    private func perform(_ change: () throws -> Void) {
        do { try change() } catch { self.error = error }
    }
}

/// Saves shortly after typing stops and when it leaves the screen. Nothing is written unless the user typed.
private struct ExerciseNoteField: View {
    let exerciseID: String
    @Binding var error: (any Error)?

    @Environment(ExerciseLibrary.self) private var library
    @State private var draft: String?

    var body: some View {
        TextField(
            "Seat height, grip, cues…",
            text: Binding(get: { draft ?? library.note(for: exerciseID) }, set: { draft = $0 }),
            axis: .vertical
        )
        .accessibilityLabel("Note")
        .task(id: draft) {
            guard draft != nil, (try? await Task.sleep(for: .seconds(0.7))) != nil else { return }
            save()
        }
        .onDisappear(perform: save)
    }

    private func save() {
        guard let draft, draft != library.note(for: exerciseID), library.definition(for: exerciseID) != nil
        else { return }
        do { try library.setNote(draft, for: exerciseID) } catch { self.error = error }
    }
}

private struct ExerciseRestPicker: View {
    let exerciseID: String
    @Binding var error: (any Error)?

    @Environment(ExerciseLibrary.self) private var library
    @Environment(AppSettings.self) private var settings

    private static let choices: [Double] = [15, 30, 45, 60, 75, 90, 105, 120, 150, 180, 210, 240, 300, 360, 480, 600]

    var body: some View {
        let current = library.restSeconds(for: exerciseID)
        // An imported value may not be one of the choices.
        let choices = Set(Self.choices + [current].compactMap(\.self)).sorted()
        Picker("Rest Time", selection: Binding(get: { current }, set: save)) {
            Text("Default (\(settings.defaultRestSeconds.clock))").tag(Double?.none)
            ForEach(choices, id: \.self) { Text($0.clock).tag(Optional($0)) }
        }
    }

    private func save(_ seconds: Double?) {
        do { try library.setRestSeconds(seconds, for: exerciseID) } catch { self.error = error }
    }
}

/// Shown for an ID that is in a workout or routine but no longer in the library.
private struct MissingExerciseView: View {
    let exerciseID: String

    @Environment(\.modelContext) private var context
    @State private var loggedName: String?
    @State private var error: (any Error)?

    var body: some View {
        List {
            Section {
                ContentUnavailableView(
                    "Exercise Deleted", systemImage: "questionmark.circle",
                    description: Text("This exercise is no longer in your list. Workouts you logged with it keep their sets."))
            }
            if loggedName != nil {
                Section("Progress") { ExerciseProgressView(exerciseID: exerciseID) }
            }
        }
        .navigationTitle(loggedName ?? String(localized: "Exercise"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            do {
                loggedName = try WorkoutHistory(context: context).entries(for: exerciseID).first?.exerciseName
            } catch {
                self.error = error
            }
        }
        .errorAlert($error)
    }
}

#Preview("Built-in", traits: .sampleData) {
    NavigationStack { ExerciseDetailView(exerciseID: "Barbell_Squat") }
}

#Preview("Missing", traits: .sampleData) {
    NavigationStack { ExerciseDetailView(exerciseID: "custom.missing") }
}
