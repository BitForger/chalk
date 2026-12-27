import ChalkCore
import SwiftData
import SwiftUI

/// A plan's workouts and exercises. Push it onto Home's navigation stack.
struct PlanPage: View {
    @Query private var plans: [TrainingPlan]

    init(id: UUID) {
        _plans = Query(filter: #Predicate { $0.id == id })
    }

    var body: some View {
        if let plan = plans.first, !plan.wasDeleted {
            PlanPageContent(plan: plan)
        } else {
            ContentUnavailableView("Plan Deleted", systemImage: "trash")
        }
    }
}

private struct ExerciseReference: Identifiable {
    let id: String
}

private struct PlanPageContent: View {
    let plan: TrainingPlan

    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.confirm) private var confirm
    @Environment(ExerciseLibrary.self) private var library
    @Query(sort: RoutineStore.sortOrder) private var routines: [Routine]
    /// Watched only so that the next workout moves on when one is finished.
    @Query private var newestFinished: [Workout]
    @State private var swapping: ExerciseReference?
    @State private var avoiding: ExerciseReference?
    @State private var isRenaming = false
    @State private var isReviewing = false
    @State private var newName = ""
    @State private var error: (any Error)?

    init(plan: TrainingPlan) {
        self.plan = plan
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.endedAt != nil }, sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        _newestFinished = Query(descriptor)
    }

    var body: some View {
        let days = daysFromNext
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(plan.name).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                        if let request = plan.request {
                            Text("\(request.daysPerWeek) days a week, \(request.minutesPerWorkout) minutes each")
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let next = days.first {
                        NextWorkoutCard(
                            routine: next, minutes: plan.request?.minutesPerWorkout,
                            openHint: "Shows the exercises", onOpen: { open(next) }, onStart: { start(next) })
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(days.dropFirst().enumerated()), id: \.element.id) { index, day in
                            if index > 0 { Divider().padding(.leading, 68) }
                            PlanDayRow(
                                routine: day, place: index, minutes: plan.request?.minutesPerWorkout,
                                onOpen: { open(day) }, onStart: { start(day) })
                        }
                    }
                    if days.count > 1 {
                        Text("Workouts take turns. You can start any of them.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    PlanReviewOffer(plan: plan) { isReviewing = true }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Exercises").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    let ids = exerciseIDs(in: days)
                    ForEach(ids, id: \.self) { id in
                        if id != ids.first { Divider().padding(.leading, 64) }
                        exerciseMenu(id, days: days)
                    }
                    Text("Swapping changes every workout in this plan.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 8)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .frame(maxWidth: 700, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitleWhenScrolled(plan.name, past: 40)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { SharePlanButton(plan: plan) }
            ToolbarItem(placement: .primaryAction) {
                Menu("More", systemImage: "ellipsis") {
                    Button("Change Plan…", systemImage: "arrow.triangle.2.circlepath") { isReviewing = true }
                    Button("Rename", systemImage: "pencil") {
                        newName = plan.name
                        isRenaming = true
                    }
                    Button("Delete Plan", systemImage: "trash", role: .destructive, action: requestDelete)
                }
            }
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

    /// The plan's workouts in the order they come up, starting with the next one.
    private var daysFromNext: [Routine] {
        _ = newestFinished.first?.endedAt
        let days = plan.days(in: routines)
        let next = try? PlanStore(context: context).nextRoutine(in: plan)
        guard let index = days.firstIndex(where: { $0 === next }) else { return days }
        return Array(days[index...] + days[..<index])
    }

    private func open(_ day: Routine) { router.homePath.append(.routine(day.id)) }

    private func start(_ day: Routine) { perform { try app.start(day) } }

    private func exerciseMenu(_ id: String, days: [Routine]) -> some View {
        PlanOptionsRow {
            Button("Swap Exercise", systemImage: "arrow.left.arrow.right") { swapping = ExerciseReference(id: id) }
            Button("Avoid Exercise…", systemImage: "hand.raised") { avoiding = ExerciseReference(id: id) }
        } label: {
            HStack(spacing: 12) {
                ExerciseTile(exerciseID: id)
                Text(library.definition(for: id)?.name ?? loggedName(id)).font(.headline)
            }
        }
        .padding(.vertical, 6)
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
        ) {
            perform { try PlanStore(context: context).delete(plan) }
            // Also when only saving failed, since the plan is gone from memory then.
            if plan.wasDeleted { dismiss() }
        }
    }

    private func perform(_ change: () throws -> Void) {
        do { try change() } catch { self.error = error }
    }
}

/// A workout that comes after the next one: tap for the details, or start it right away.
private struct PlanDayRow: View {
    let routine: Routine
    /// 0 for the one right after the next workout.
    let place: Int
    let minutes: Int?
    let onOpen: () -> Void
    let onStart: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.workoutCovers) private var covers

    var body: some View {
        let exerciseIDs = routine.orderedExercises.map(\.exerciseID)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    CoverView(cover: covers.cover(routineID: routine.id, exerciseIDs: exerciseIDs), size: 56)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(caption).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(routine.name).font(.headline)
                        Text(RoutineLength.text(exercises: exerciseIDs.count, minutes: minutes))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Shows the exercises")
            Button("Start", action: onStart)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .fontWeight(.semibold)
                .accessibilityLabel("Start \(routine.name)")
                .accessibilityInputLabels(["Start \(routine.name)", "Start"])
        }
        .padding(.vertical, 8)
    }

    private var caption: LocalizedStringKey {
        switch place {
        case 0: "Then"
        case 1: "After that"
        default: "Later"
        }
    }
}
