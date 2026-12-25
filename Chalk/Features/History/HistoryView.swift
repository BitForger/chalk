import ChalkCore
import SwiftData
import SwiftUI

struct HistoryView: View {
    @Environment(WorkoutSessionStore.self) private var session
    @Environment(ExerciseLibrary.self) private var library
    @Environment(AppRouter.self) private var router
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var model = HistoryModel()
    @State private var selection: WorkoutSummary.ID?
    @State private var isWide = false

    var body: some View {
        // Not a split view: inside a tab, iPadOS moves its columns after the first visit.
        HStack(spacing: 0) {
            NavigationStack {
                HistoryList(
                    model: model, selection: $selection,
                    // Beside the title, a narrow column cuts the field short.
                    searchPlacement: showsDetail ? .navigationBarDrawer(displayMode: .always) : .automatic,
                    onDelete: didDelete)
                    .navigationLinkIndicatorVisibility(showsDetail ? .hidden : .automatic)
                    .navigationTitle("History")
                    // In the bar itself, which is otherwise an empty row above the title.
                    .toolbarTitleDisplayMode(showsDetail ? .inlineLarge : .automatic)
                    // Without room for two columns, the workout covers the list.
                    .navigationDestination(item: showsDetail ? .constant(nil) : $selection) { detail(for: $0) }
            }
            .frame(width: showsDetail ? 340 : nil)
            if showsDetail {
                Divider().ignoresSafeArea()
                NavigationStack {
                    if let selection {
                        detail(for: selection)
                    } else {
                        ContentUnavailableView(
                            "No Workout Selected", systemImage: "calendar",
                            description: Text("Choose a workout to see its sets."))
                    }
                }
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { isWide = $0 }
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

    /// Whether there is room for a workout beside the list. A phone on its side is wide too, but not tall enough.
    private var showsDetail: Bool { isWide && sizeClass == .regular }

    @ViewBuilder private func detail(for id: WorkoutSummary.ID) -> some View {
        if let workout = try? session.workout(id) {
            WorkoutDetailView(workout: workout) { didDelete(id) }
                .id(id)
        }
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
