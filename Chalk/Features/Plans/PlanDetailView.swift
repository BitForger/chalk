import ChalkCore
import SwiftData
import SwiftUI

/// What the plan screen leaves to the screen under it, to be done once it has closed.
enum PlanExit {
    case start(Routine)
    case delete
}

/// A plan's workouts and exercises. Present it as a sheet; it brings its own navigation stack.
struct PlanDetailView: View {
    let plan: TrainingPlan
    /// Called just before the sheet closes.
    let onExit: (PlanExit) -> Void

    var body: some View {
        NavigationStack {
            if !plan.wasDeleted {
                PlanDetailContent(plan: plan, onExit: onExit)
            }
        }
        .confirmationHost()
    }
}

private struct ExerciseReference: Identifiable {
    let id: String
}

private struct PlanDetailContent: View {
    let plan: TrainingPlan
    let onExit: (PlanExit) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.confirm) private var confirm
    @Environment(ExerciseLibrary.self) private var library
    @Query(sort: RoutineStore.sortOrder) private var routines: [Routine]
    @State private var openDay: Routine?
    @State private var startsAfterDay: Routine?
    @State private var swapping: ExerciseReference?
    @State private var avoiding: ExerciseReference?
    @State private var isRenaming = false
    @State private var isReviewing = false
    @State private var newName = ""
    @State private var error: (any Error)?

    var body: some View {
        let days = plan.days(in: routines)
        let next = try? PlanStore(context: context).nextRoutine(in: plan)
        List {
            Section {
                ForEach(days) { day in
                    PlanDayRow(
                        routine: day, isNext: day === next, onOpen: { openDay = day }, onStart: { leave(.start(day)) })
                }
            } header: {
                Text("Workouts")
            } footer: {
                Text("Workouts take turns. You can start any of them.")
            }
            Section {
                ForEach(exerciseIDs(in: days), id: \.self) { id in
                    exerciseMenu(id)
                }
            } header: {
                Text("Exercises")
            } footer: {
                Text("Swapping changes every workout in this plan.")
            }
        }
        .navigationTitle(plan.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close") { dismiss() }
            }
            ToolbarItem(placement: .primaryAction) { SharePlanButton(plan: plan) }
            ToolbarItem(placement: .primaryAction) {
                Menu("More", systemImage: "ellipsis.circle") {
                    Button("Change Plan…", systemImage: "arrow.triangle.2.circlepath") { isReviewing = true }
                    Button("Rename", systemImage: "pencil") {
                        newName = plan.name
                        isRenaming = true
                    }
                    Button("Delete Plan", systemImage: "trash", role: .destructive, action: requestDelete)
                }
            }
        }
        .sheet(item: $openDay, onDismiss: startIfRequested) { day in
            RoutineDetailView(routine: day) { startsAfterDay = day }
        }
        .sheet(item: $swapping) { exercise in
            SwapExerciseSheet(
                exerciseID: exercise.id, equipment: plan.equipment, excluded: neighbors(of: exercise.id, in: days),
                footer: "Sets and reps stay the same. Weights start empty."
            ) { replace(exercise.id, with: $0) }
        }
        .sheet(item: $avoiding) { AvoidExerciseSheet(exerciseID: $0.id) }
        .sheet(isPresented: $isReviewing) { PlanReviewSheet(plan: plan) }
        .alert("Rename Plan", isPresented: $isRenaming) {
            TextField("Plan Name", text: $newName)
                .textInputAutocapitalization(.words)
            Button("Save", action: rename)
            Button("Cancel", role: .cancel) {}
        }
        .errorAlert($error)
    }

    private func exerciseMenu(_ id: String) -> some View {
        PlanOptionsRow {
            Button("Swap Exercise", systemImage: "arrow.left.arrow.right") { swapping = ExerciseReference(id: id) }
            Button("Avoid Exercise…", systemImage: "hand.raised") { avoiding = ExerciseReference(id: id) }
        } label: {
            Text(library.definition(for: id)?.name ?? loggedName(id))
        }
    }

    /// Each exercise once, in the order it first comes up.
    private func exerciseIDs(in days: [Routine]) -> [String] {
        var seen: Set<String> = []
        return days.flatMap(\.orderedExercises).map(\.exerciseID).filter { seen.insert($0).inserted }
    }

    private func loggedName(_ id: String) -> String {
        routines.lazy.flatMap(\.orderedExercises).first { $0.exerciseID == id }?.exerciseName ?? id
    }

    /// What the workouts with this exercise already have.
    private func neighbors(of id: String, in days: [Routine]) -> Set<String> {
        Set(days.map { $0.orderedExercises.map(\.exerciseID) }.filter { $0.contains(id) }.joined())
    }

    private func replace(_ id: String, with definition: ExerciseDefinition) {
        perform { try PlanStore(context: context).replaceExercise(id, with: definition, in: plan) }
    }

    private func rename() {
        guard !newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        perform { try PlanStore(context: context).rename(plan, to: newName) }
    }

    private func requestDelete() {
        confirm(
            Text("Delete “\(plan.name)”?"),
            message: Text("Its routines are deleted too. Workouts you did with it are kept in your history."),
            button: "Delete Plan"
        ) { leave(.delete) }
    }

    private func leave(_ exit: PlanExit) {
        onExit(exit)
        dismiss()
    }

    /// Leaves only once the day's sheet is gone, so the workout can present its own screen.
    private func startIfRequested() {
        guard let day = startsAfterDay else { return }
        startsAfterDay = nil
        leave(.start(day))
    }

    private func perform(_ change: () throws -> Void) {
        do { try change() } catch { self.error = error }
    }
}

/// One of the plan's workouts: tap for the details, or start it right away.
private struct PlanDayRow: View {
    let routine: Routine
    let isNext: Bool
    let onOpen: () -> Void
    let onStart: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 4) {
                    if isNext {
                        Text("Up Next")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tint)
                    }
                    RoutineRowLabel(routine: routine)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the exercises")
            Button(action: onStart) {
                Text("Start").frame(minHeight: 30)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .fontWeight(.semibold)
            .accessibilityLabel("Start \(routine.name)")
            .accessibilityInputLabels(["Start \(routine.name)", "Start"])
        }
    }
}
