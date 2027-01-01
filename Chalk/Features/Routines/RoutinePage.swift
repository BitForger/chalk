import ChalkCore
import SwiftData
import SwiftUI

/// Everything in a routine, laid out like an album, with Start and Edit. Push it onto Home's navigation stack.
struct RoutinePage: View {
    @Query private var routines: [Routine]
    /// Here, so that the editor stays open with what was typed when the routine is deleted elsewhere.
    @State private var edited: Routine?

    init(id: UUID) {
        _routines = Query(filter: #Predicate { $0.id == id })
    }

    var body: some View {
        Group {
            if let routine = routines.first, !routine.wasDeleted {
                RoutinePageContent(routine: routine) { edited = routine }
            } else {
                ContentUnavailableView("Routine Deleted", systemImage: "trash")
            }
        }
        .sheet(item: $edited) { RoutineEditorView(routine: $0) }
    }
}

private struct RoutinePageContent: View {
    let routine: Routine
    let onEdit: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.confirm) private var confirm
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.workoutCovers) private var covers
    @Environment(ExerciseLibrary.self) private var library
    @Environment(AppSettings.self) private var settings
    @Query private var lastWorkouts: [Workout]
    @State private var isShowingMuscles = false
    @State private var error: (any Error)?
    /// What the next workout starts with, by the ID of the routine's exercise.
    @State private var next: [UUID: String] = [:]

    init(routine: Routine, onEdit: @escaping () -> Void) {
        self.routine = routine
        self.onEdit = onEdit
        let id: UUID? = routine.id
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.routineID == id && $0.endedAt != nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        _lastWorkouts = Query(descriptor)
    }

    var body: some View {
        // Reads through a draft so the preview and the editor always agree.
        let draft = RoutineDraft(routine)
        let muscles = MuscleLoadSummary(draft) { library.definition(for: $0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header(draft)
                HStack(spacing: 10) {
                    Button(action: start) {
                        Label("Start", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel("Start \(draft.name)")
                    .accessibilityInputLabels(["Start \(draft.name)", "Start"])
                    Button(action: onEdit) {
                        Text("Edit").frame(minWidth: 60, minHeight: 32)
                    }
                    .buttonStyle(.bordered)
                }
                .font(.headline)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                if !draft.notes.isEmpty { Text(draft.notes) }
                if draft.exercises.isEmpty {
                    Text("No exercises yet. Choose Edit to add some.").foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(draft.exercises.enumerated()), id: \.element.id) { index, exercise in
                            if index > 0 { Divider().padding(.leading, 92) }
                            NavigationLink(value: HomeRoute.exercise(exercise.exerciseID)) {
                                RoutineExerciseSummary(
                                    number: index + 1, exercise: exercise,
                                    supersetNumber: draft.supersetNumber(of: exercise),
                                    next: next[exercise.id])
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Shows exercise details")
                        }
                    }
                    MuscleSummaryCard(
                        summary: muscles, showsProgress: false,
                        lastLine: muscles.plannedSets == 0 ? nil : Text(SetCount.sets(Double(muscles.plannedSets)))
                    ) { isShowingMuscles = true }
                        .padding(16)
                        .background(.fill.quaternary, in: .rect(cornerRadius: 24))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .frame(maxWidth: 700, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        // Shown large next to the cover.
        .navigationTitleWhenScrolled(draft.name, past: 90)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("More", systemImage: "ellipsis") {
                    Button("Duplicate", systemImage: "plus.square.on.square", action: duplicate)
                    Button("Delete Routine", systemImage: "trash", role: .destructive, action: requestDelete)
                }
            }
        }
        .sheet(isPresented: $isShowingMuscles) { MuscleSheet(summary: muscles, showsProgress: false) }
        .errorAlert($error)
        .onAppear(perform: loadNext)
        .onReceive(NotificationCenter.default.storeChanges.receive(on: RunLoop.main)) { _ in loadNext() }
        .onChange(of: settings.raisesTargets, loadNext)
        .onChange(of: settings.weightSteps, loadNext)
    }

    /// Works out the numbers once per change, as it reads the history of every exercise.
    private func loadNext() {
        guard !routine.wasDeleted else { return }
        let reader = ProgressionReader(context: context, settings: settings)
        do {
            var loaded: [UUID: String] = [:]
            for exercise in routine.orderedExercises {
                guard let definition = library.definition(for: exercise.exerciseID),
                      let numbers = try reader.next(for: exercise, definition: definition) else { continue }
                loaded[exercise.id] = RoutineTargetText.next(
                    weightKilograms: numbers.weightKilograms, reps: numbers.reps,
                    tracking: definition.tracking, unit: settings.weightUnit)
            }
            next = loaded
        } catch {
            self.error = error
        }
    }

    private func header(_ draft: RoutineDraft) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 18))
        let sets = draft.exercises.reduce(0) { $0 + $1.sets.count }
        return layout {
            CoverView(
                cover: covers.cover(routineID: routine.id, exerciseIDs: draft.exercises.map(\.exerciseID)), size: 128)
            VStack(alignment: .leading, spacing: 3) {
                Text(draft.name).font(.title.bold()).accessibilityAddTraits(.isHeader)
                Text("^[\(draft.exercises.count) exercise](inflect: true), ^[\(sets) set](inflect: true)")
                    .foregroundStyle(.secondary)
                if let last = lastWorkouts.first {
                    Text("Last done: \(last.startedAt.recentDay), \((last.duration ?? 0).workoutLength)")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Not done yet").foregroundStyle(.secondary)
                }
            }
        }
    }

    private func start() {
        do { try app.start(routine) } catch { self.error = error }
    }

    private func duplicate() {
        do {
            do {
                try RoutineStore(context: context).duplicate(routine)
                dismiss()
            } catch is SaveError { throw RoutineNotCreatedError() }
        } catch {
            self.error = error
        }
    }

    private func requestDelete() {
        confirm(
            Text("Delete “\(routine.name)”?"), message: Text("Workouts you did with it stay in your history."),
            button: "Delete Routine"
        ) {
            do { try RoutineStore(context: context).delete(routine) } catch { self.error = error }
            // Also when only saving failed, since the routine is gone from memory then.
            if routine.wasDeleted { dismiss() }
        }
    }
}
