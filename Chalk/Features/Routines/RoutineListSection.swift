import ChalkCore
import SwiftData
import SwiftUI

/// The user's routines as a `Section`, for the list on the Workout tab.
struct RoutineListSection: View {
    /// Called when the user starts a routine.
    let onStart: (Routine) -> Void

    @Environment(\.modelContext) private var context
    @Query(sort: RoutineStore.sortOrder) private var routines: [Routine]
    @State private var isCreating = false
    @State private var error: (any Error)?

    init(onStart: @escaping (Routine) -> Void) {
        self.onStart = onStart
    }

    var body: some View {
        Section("Routines") {
            if routines.isEmpty {
                RoutineEmptyRow()
            }
            ForEach(routines) { routine in
                RoutineRow(
                    routine: routine,
                    moveUp: routine === routines.first ? nil : { move(routine, by: -1) },
                    moveDown: routine === routines.last ? nil : { move(routine, by: 1) },
                    onStart: { onStart(routine) },
                    error: $error
                )
            }
            .onMove(perform: move)
            // Presentation is attached to rows because modifiers on a section repeat for each of its rows.
            Button("New Routine", systemImage: "plus") { isCreating = true }
                .sheet(isPresented: $isCreating) { RoutineEditorView() }
                .errorAlert($error)
        }
    }

    private func move(_ routine: Routine, by offset: Int) {
        guard let index = routines.firstIndex(where: { $0 === routine }) else { return }
        let target = index + offset
        guard routines.indices.contains(target) else { return }
        var order = routines
        order.swapAt(index, target)
        save(order)
    }

    private func move(from offsets: IndexSet, to destination: Int) {
        var order = routines
        order.move(fromOffsets: offsets, toOffset: destination)
        save(order)
    }

    private func save(_ order: [Routine]) {
        do {
            try RoutineStore(context: context).reorder(order)
        } catch {
            self.error = error
        }
    }
}

#if DEBUG
#Preview("Routines", traits: .sampleData) {
    NavigationStack {
        List { RoutineListSection { _ in } }
            .navigationTitle("Workout")
    }
}
#endif
