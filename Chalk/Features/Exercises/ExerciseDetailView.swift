import ChalkCore
import SwiftData
import SwiftUI

/// One exercise. Push it onto a navigation stack.
struct ExerciseDetailView: View {
    let exerciseID: String

    @Environment(ExerciseLibrary.self) private var library
    /// Keeps the screen filled in while it closes after deleting.
    @State private var deleted: ExerciseDefinition?
    /// Here, so that the editor stays open with what was typed when the exercise is deleted elsewhere.
    @State private var editing: ExerciseDraft?

    var body: some View {
        Group {
            if let exercise = library.definition(for: exerciseID) ?? deleted {
                ExerciseDetailContent(exercise: exercise, deleted: $deleted, editing: $editing)
            } else {
                MissingExerciseView(exerciseID: exerciseID)
            }
        }
        .sheet(item: $editing) { ExerciseEditorView(draft: $0) }
    }
}

private struct ExerciseDetailContent: View {
    let exercise: ExerciseDefinition
    @Binding var deleted: ExerciseDefinition?
    @Binding var editing: ExerciseDraft?

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var isAvoiding = false
    @Environment(\.confirm) private var confirm
    @State private var error: (any Error)?
    /// `nil` until the screen has looked whether the exercise was ever done.
    @State private var page: Page?

    private enum Page: CaseIterable {
        case progress, howTo, notes

        var name: LocalizedStringKey {
            switch self {
            case .progress: "Progress"
            case .howTo: "How To"
            case .notes: "Notes"
            }
        }
    }

    var body: some View {
        List {
            Group {
                VStack(alignment: .leading, spacing: 16) {
                    ExerciseStage(exercise: exercise)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(exercise.name)
                            .font(.title.bold())
                            .accessibilityAddTraits(.isHeader)
                        if let muscles { Text(muscles).foregroundStyle(.secondary) }
                    }
                }
                if library.isHidden(exercise.id) {
                    VStack(alignment: .leading, spacing: 4) {
                        Button("Unhide Exercise", systemImage: "eye") { setHidden(false) }
                        Text("This exercise is hidden from the exercise list.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Picker("Show", selection: Binding(get: { page ?? .progress }, set: { page = $0 })) {
                    ForEach(Page.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                .controlSize(.large)
            }
            .listRowSeparator(.hidden)
            switch page ?? .progress {
            case .progress:
                ExerciseProgressView(exerciseID: exercise.id).listRowSeparator(.hidden)
            case .howTo: howTo
            case .notes: notes
            }
        }
        .listStyle(.plain)
        .onAppear {
            // Someone who has never done it wants to know how first.
            guard page == nil else { return }
            page = hasBeenDone || exercise.steps.isEmpty ? .progress : .howTo
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitleWhenScrolled(exercise.name, past: 240)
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
        // On the list, because the button that opens it is replaced once the exercise is avoided.
        .sheet(isPresented: $isAvoiding) { AvoidExerciseSheet(exerciseID: exercise.id) }
        .errorAlert($error)
    }

    @ViewBuilder private var howTo: some View {
        ForEach(Array(exercise.steps.enumerated()), id: \.offset) { index, step in
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(index + 1, format: .number)
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(.tint)
                    .frame(minWidth: 20)
                Text(step)
            }
            .accessibilityElement(children: .combine)
        }
        if !exercise.alternateNames.isEmpty {
            LabeledContent("Also Called", value: exercise.alternateNameList)
        }
        LabeledContent("Equipment", value: exercise.equipment.name)
        LabeledContent("Tracks", value: exercise.tracking.exerciseTrackingTitle)
    }

    @ViewBuilder private var notes: some View {
        ExerciseNoteField(exerciseID: exercise.id, error: $error)
        ExerciseRestPicker(exerciseID: exercise.id, error: $error)
        if library.isAvoided(exercise.id) {
            VStack(alignment: .leading, spacing: 4) {
                Button("Allow This Exercise Again", systemImage: "arrow.uturn.backward") {
                    perform { try library.setAvoided(false, for: exercise.id) }
                }
                Text("Chalk won’t suggest this exercise.").font(.footnote).foregroundStyle(.secondary)
            }
        } else {
            Button("Avoid This Exercise…", systemImage: "hand.raised") { isAvoiding = true }
        }
    }

    /// "Quadriceps, with glutes and hamstrings"
    private var muscles: String? {
        guard !exercise.primaryMuscles.isEmpty else { return nil }
        let main = exercise.primaryMuscles.map(\.name).formatted(.list(type: .and))
        guard !exercise.secondaryMuscles.isEmpty else { return main }
        let others = exercise.secondaryMuscles.map(\.name.localizedLowercase).formatted(.list(type: .and))
        return String(localized: "\(main), with \(others)")
    }

    private var hasBeenDone: Bool {
        // Only decides what is shown first. The progress page reports a problem with reading the history.
        (try? WorkoutHistory(context: context).entries(for: exercise.id).isEmpty) != true
    }

    private var moreMenu: some View {
        Menu("More", systemImage: "ellipsis") {
            if exercise.isCustom {
                Button("Edit", systemImage: "pencil") { editing = ExerciseDraft(editing: exercise) }
            }
            if library.isHidden(exercise.id) {
                Button("Unhide", systemImage: "eye") { setHidden(false) }
            } else {
                Button("Hide", systemImage: "eye.slash") { setHidden(true) }
            }
            if exercise.isCustom {
                Button("Delete", systemImage: "trash", role: .destructive, action: requestDelete)
            }
        }
    }

    private func setHidden(_ value: Bool) {
        perform { try library.setHidden(value, for: exercise.id) }
    }

    private func requestDelete() {
        confirm(
            Text("Delete “\(exercise.name)”?"), message: Text("Workouts you logged with it keep their sets."),
            button: "Delete Exercise", action: delete)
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

/// The large picture at the top: the figure in motion, or the muscle.
private struct ExerciseStage: View {
    let exercise: ExerciseDefinition

    var body: some View {
        Group {
            if let figure = FigureLibrary.figure(for: exercise.id) {
                ExerciseFigureView(figure: figure, name: exercise.name, colors: CoverStyle.stage.figure).padding(12)
            } else {
                ExercisePicture(exerciseID: exercise.id, style: .stage).frame(height: 180)
            }
        }
        .frame(maxWidth: .infinity)
        .background(CoverStyle.stage.background)
        .clipShape(.rect(cornerRadius: 28))
    }
}

/// Saves on every edit, so a failure is reported while the note is still on screen.
private struct ExerciseNoteField: View {
    let exerciseID: String
    @Binding var error: (any Error)?

    @Environment(ExerciseLibrary.self) private var library

    var body: some View {
        TextField(
            "Seat height, grip, cues…",
            text: Binding(get: { library.note(for: exerciseID) }, set: save),
            axis: .vertical
        )
        .accessibilityLabel("Note")
    }

    private func save(_ note: String) {
        // Text fields also report their value when nothing changed, for example on losing focus.
        guard note != library.note(for: exerciseID) else { return }
        do { try library.setNote(note, for: exerciseID) } catch { self.error = error }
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
