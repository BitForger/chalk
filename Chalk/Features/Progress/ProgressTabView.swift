import ChalkCore
import SwiftData
import SwiftUI

/// Charts of the whole training: the last weeks, the muscles and the lifts the user follows.
struct ProgressTabView: View {
    @Environment(\.modelContext) private var context
    @Environment(ExerciseLibrary.self) private var library
    @Environment(AppRouter.self) private var router
    @State private var loader = StatisticsLoader<TrainingOverview>()

    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemBackground).ignoresSafeArea()
                if let overview = loader.value {
                    if overview.isEmpty {
                        ContentUnavailableView {
                            Label("No Progress Yet", systemImage: "chart.line.uptrend.xyaxis")
                        } description: {
                            Text("Finish a workout to see your weeks, muscles and lifts here.")
                        } actions: {
                            Button("Go to Home") { router.tab = .home }.buttonStyle(.borderedProminent)
                        }
                    } else {
                        ScrollView { ProgressOverview(overview: overview) }
                    }
                } else if !loader.hasFailed {
                    ProgressView()
                } else {
                    Button("Try Again", action: loader.retry)
                }
            }
            .animation(Motion.fade, value: loader.value == nil)
            .navigationTitle("Progress")
            .toolbarTitleDisplayMode(.inlineLarge)
            .navigationDestination(for: ProgressRoute.self) { route in
                switch route {
                case .exercise(let id):
                    PinnedExerciseView(exerciseID: id, loggedName: loader.value?.exercises[id]?.loggedName)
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
}

enum ProgressRoute: Hashable {
    case exercise(String)
}

private struct ProgressOverview: View {
    let overview: TrainingOverview

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isWide = sizeClass == .regular && !typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 28) {
            EqualColumns(count: isWide ? 2 : 1, spacing: 28) {
                WeeksCard(overview: overview)
                MuscleSetsSection(muscles: overview.muscles)
            }
            LiftsSection(overview: overview, columns: isWide ? 2 : 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 1000)
        .frame(maxWidth: .infinity)
    }
}

#Preview(traits: .sampleData) {
    ProgressTabView()
}
