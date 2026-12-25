import ChalkCore
import SwiftUI

/// Finished workouts by month, with search.
struct HistoryList: View {
    @Environment(AppRouter.self) private var router
    @Bindable var model: HistoryModel
    @Binding var selection: WorkoutSummary.ID?
    var searchPlacement = SearchFieldPlacement.automatic
    let onDelete: (WorkoutSummary.ID) -> Void

    var body: some View {
        List(selection: $selection) {
            ForEach(model.months) { month in
                Section {
                    ForEach(month.workouts) { workout in
                        HistoryRow(workout: workout) { onDelete(workout.id) }
                    }
                } header: {
                    HistoryMonthHeader(month: month)
                }
            }
        }
        .searchable(text: $model.query, placement: searchPlacement, prompt: "Titles, notes and exercises")
        .overlay {
            if model.workouts == nil, model.didFail {
                ContentUnavailableView {
                    Label("Couldn’t Load Your History", systemImage: "exclamationmark.triangle")
                } actions: {
                    Button("Try Again", action: model.retry)
                        .buttonStyle(.borderedProminent)
                }
            } else if model.workouts == nil {
                ProgressView()
            } else if model.months.isEmpty {
                if model.query.isEmpty {
                    ContentUnavailableView {
                        Label("No Workouts Yet", systemImage: "calendar")
                    } description: {
                        Text("Workouts you finish appear here.")
                    } actions: {
                        Button("Go to Workout") { router.tab = .workout }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    ContentUnavailableView.search(text: model.query)
                }
            }
        }
    }
}

private struct HistoryMonthHeader: View {
    let month: HistoryMonth

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                name
                Spacer()
                count
            }
            VStack(alignment: .leading) {
                name
                count
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var name: some View { Text(month.start, format: .dateTime.month(.wide).year()) }
    private var count: some View { Text("^[\(month.workouts.count) workout](inflect: true)") }
}
