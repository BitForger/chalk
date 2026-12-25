import ChalkCore
import SwiftData
import SwiftUI

struct HomeView: View {
    @Environment(\.modelContext) private var context
    @Environment(ExerciseLibrary.self) private var library
    @Environment(AppRouter.self) private var router
    @State private var loader = StatisticsLoader<TrainingOverview>()

    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                if let overview = loader.value {
                    if overview.isEmpty {
                        HomeEmptyView(start: openWorkoutTab)
                    } else {
                        ScrollView { HomeContent(overview: overview) }
                    }
                } else if !loader.hasFailed {
                    ProgressView()
                } else {
                    Button("Try Again", action: loader.retry)
                }
            }
            .animation(Motion.fade, value: loader.value == nil)
            .navigationTitle("Home")
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .workout(let id): HomeWorkoutView(id: id)
                case .day(let day, let ids): DayWorkoutsView(day: day, workouts: loader.value?.workouts(withIDs: ids) ?? [])
                case .exercise(let id): PinnedExerciseView(exerciseID: id, loggedName: loader.value?.exercises[id]?.loggedName)
                }
            }
        }
        .task(id: loader.revision) { await load() }
        .errorAlert($loader.error)
    }

    private func load() async {
        let reader = StatisticsReader(container: context.container)
        await loader.load {
            let muscles = Dictionary(
                library.all.map { ($0.id, $0.primaryMuscles) }, uniquingKeysWith: { first, _ in first })
            return try await reader.overview(primaryMuscles: muscles, now: .now, calendar: .current)
        }
    }

    private func openWorkoutTab() { router.tab = .workout }
}

#Preview(traits: .sampleData) {
    HomeView()
}
