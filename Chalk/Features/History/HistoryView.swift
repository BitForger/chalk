import ChalkCore
import SwiftData
import SwiftUI

struct HistoryView: View {
    @Environment(WorkoutSessionStore.self) private var session
    @Environment(ExerciseLibrary.self) private var library
    @Environment(AppRouter.self) private var router
    @State private var model = HistoryModel()
    @State private var selection: WorkoutSummary.ID?

    var body: some View {
        NavigationSplitView {
            HistoryList(model: model, selection: $selection, onDelete: didDelete)
                .navigationTitle("History")
                .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 440)
        } detail: {
            if let selection, let workout = try? session.workout(selection) {
                WorkoutDetailView(workout: workout) { didDelete(selection) }
                    .id(selection)
            } else {
                ContentUnavailableView(
                    "No Workout Selected", systemImage: "calendar",
                    description: Text("Choose a workout to see its sets."))
            }
        }
        .navigationSplitViewStyle(.balanced)
        .task(id: Refresh(isVisible: router.tab == .history, revision: model.revision)) {
            guard router.tab == .history else { return }
            await model.refresh(from: session.context.container, exercises: library.all)
        }
        .onReceive(
            // Imports may save from a background context.
            NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: RunLoop.main)
        ) { _ in
            model.storeDidSave()
        }
        .errorAlert($model.error)
    }

    private func didDelete(_ id: WorkoutSummary.ID) {
        if selection == id { selection = nil }
        model.remove(id)
    }

    /// Restarts loading after a save, but only while the user is looking.
    private struct Refresh: Equatable {
        let isVisible: Bool
        let revision: Int
    }
}

extension WorkoutSessionStore {
    /// The stored workout, or `nil` if it has been deleted.
    func workout(_ id: PersistentIdentifier) throws -> Workout? {
        var descriptor = FetchDescriptor<Workout>(predicate: #Predicate { $0.persistentModelID == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}

#Preview(traits: .sampleData) {
    HistoryView()
}
