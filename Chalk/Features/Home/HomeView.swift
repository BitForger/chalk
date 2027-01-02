import ChalkCore
import SwiftData
import SwiftUI

/// Where a workout is chosen and started.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Query(sort: PlanStore.sortOrder) private var plans: [TrainingPlan]
    @Query(sort: RoutineStore.sortOrder) private var allRoutines: [Routine]
    @Query private var recent: [Workout]
    @State private var sheet: HomeSheet?
    @State private var error: (any Error)?

    init() {
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.endedAt != nil }, sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        descriptor.fetchLimit = 5
        _recent = Query(descriptor)
    }

    /// Without the ones that belong to a plan, which are on the plan's page.
    private var routines: [Routine] {
        let planned = Set(plans.flatMap(\.routineIDs))
        return allRoutines.filter { !planned.contains($0.id) }
    }

    var body: some View {
        @Bindable var router = router
        let routines = routines
        NavigationStack(path: $router.homePath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let discardError = app.discardError {
                        Label(discardError.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                    if plans.isEmpty && routines.isEmpty {
                        HomeFirstSteps(hasWorkouts: !recent.isEmpty, sheet: $sheet, onStartEmpty: startEmpty)
                    } else {
                        ForEach(plans) { plan in
                            HomePlanCard(plan: plan, onStart: start, onReview: { sheet = .reviewPlan(plan) })
                        }
                        RoutineGrid(
                            routines: routines, allRoutines: allRoutines, hasPlan: !plans.isEmpty, sheet: $sheet,
                            error: $error, onStart: start, onStartEmpty: startEmpty)
                    }
                    if !recent.isEmpty { RecentWorkouts(workouts: recent, error: $error) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Home")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("New", systemImage: "plus") {
                        Button("New Routine", systemImage: "square.and.pencil") { sheet = .newRoutine }
                        Button("New Plan", systemImage: "wand.and.stars") { sheet = .newPlan }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { router.isSettingsOpen = true }
                }
            }
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .routine(let id): RoutinePage(id: id)
                case .plan(let id): PlanPage(id: id)
                case .workout(let id): HomeWorkoutView(id: id)
                case .exercise(let id): ExerciseDetailView(exerciseID: id)
                }
            }
        }
        .sheet(item: $sheet) { content(of: $0) }
        .errorAlert($error)
        .onAppear(perform: resumeRoutine)
    }

    @ViewBuilder
    private func content(of sheet: HomeSheet) -> some View {
        switch sheet {
        case .newRoutine: RoutineEditorView()
        case .editRoutine(let routine): RoutineEditorView(routine: routine)
        case .unsavedRoutine(let source): RoutineEditorView(unsaved: source)
        case .newPlan: PlanBuilderSheet()
        case .reviewPlan(let plan): PlanReviewSheet(plan: plan)
        }
    }

    /// Opens the routine that was being edited when iOS closed the app.
    private func resumeRoutine() {
        guard let source = app.routineToResume else { return }
        app.routineToResume = nil
        switch source {
        case .new:
            sheet = .newRoutine
        case .routine(let id):
            sheet = allRoutines.first { $0.id == id }.map { .editRoutine($0) } ?? .unsavedRoutine(source)
        case .workout:
            sheet = .unsavedRoutine(source)
        }
    }

    private func start(_ routine: Routine) {
        do { try app.start(routine) } catch { self.error = error }
    }

    private func startEmpty() {
        do { try app.startEmpty() } catch { self.error = error }
    }
}

#Preview(traits: .sampleData) {
    HomeView()
}
