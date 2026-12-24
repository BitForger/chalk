import ChalkCore
import SwiftData
import SwiftUI

/// Charts and records for one exercise. Sits inside another screen's scroll view or list.
struct ExerciseProgressView: View {
    let exerciseID: String

    var body: some View {
        // A different exercise starts over with its own data and choices.
        ExerciseProgressLoader(exerciseID: exerciseID).id(exerciseID)
    }
}

private struct ExerciseProgressLoader: View {
    let exerciseID: String

    @Environment(\.modelContext) private var context
    @Environment(ExerciseLibrary.self) private var library
    @State private var loader = StatisticsLoader<ExerciseHistory>()

    var body: some View {
        VStack {
            if let history = loader.value {
                if history.sessions.isEmpty {
                    ContentUnavailableView(
                        "No Progress Yet", systemImage: "chart.xyaxis.line",
                        description: Text("Finish a workout with this exercise to see your progress and records here."))
                } else {
                    ExerciseProgressContent(history: history, tracking: library.definition(for: exerciseID)?.tracking)
                }
            } else if loader.error == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 240)
            } else {
                Button("Try Again", action: loader.retry).frame(maxWidth: .infinity, minHeight: 240)
            }
        }
        .task(id: loader.revision) { await load() }
        .errorAlert($loader.error)
    }

    private func load() async {
        let reader = StatisticsReader(container: context.container)
        await loader.load { try await reader.history(for: exerciseID) }
    }
}

#Preview("Progress", traits: .sampleData) {
    ScrollView { ExerciseProgressView(exerciseID: "Barbell_Squat").padding() }
}

#Preview("No data", traits: .sampleData) {
    ScrollView { ExerciseProgressView(exerciseID: "Plank").padding() }
}
