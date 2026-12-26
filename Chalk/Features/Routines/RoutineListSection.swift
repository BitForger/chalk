import ChalkCore
import SwiftData
import SwiftUI

/// The user's routines as a `Section`, for the list on the Workout tab.
struct RoutineListSection: View {
    @Binding var sheet: WorkoutStartSheet?
    /// Called when the user starts a routine.
    let onStart: (Routine) -> Void

    @Environment(\.modelContext) private var context
    @Query(sort: RoutineStore.sortOrder) private var allRoutines: [Routine]
    @Query private var plans: [TrainingPlan]
    @State private var error: (any Error)?
    /// The routine whose row shows `error`: one that is on screen, or `nil` for the "New Routine" row.
    @State private var errorRowID: UUID?

    init(sheet: Binding<WorkoutStartSheet?>, onStart: @escaping (Routine) -> Void) {
        _sheet = sheet
        self.onStart = onStart
    }

    /// Without the ones that belong to a plan, which are listed with their plan.
    private var routines: [Routine] {
        let planned = Set(plans.flatMap(\.routineIDs))
        return allRoutines.filter { !planned.contains($0.id) }
    }

    var body: some View {
        let routines = routines
        Section("Routines") {
            if routines.isEmpty {
                RoutineEmptyRow()
            }
            ForEach(routines) { routine in
                RoutineRow(
                    routine: routine,
                    moveUp: routine === routines.first ? nil : { move(routine, by: -1) },
                    moveDown: routine === routines.last ? nil : { move(routine, by: 1) },
                    onOpen: { sheet = .routine(routine) },
                    onEdit: { sheet = .editRoutine(routine) },
                    onStart: { onStart(routine) },
                    onDuplicate: { duplicate(routine) },
                    onDelete: { delete(routine) }
                )
                .errorAlert(error(for: routine.id))
            }
            .onMove(perform: move)
            // Alerts are attached to rows because modifiers on a section repeat for each of its rows.
            Button("New Routine", systemImage: "plus") { sheet = .newRoutine }
                .errorAlert(error(for: nil))
        }
    }

    private func move(_ routine: Routine, by offset: Int) {
        guard let index = routines.firstIndex(where: { $0 === routine }) else { return }
        let target = index + offset
        guard routines.indices.contains(target) else { return }
        var order = routines
        order.swapAt(index, target)
        perform(showingErrorsOn: routine) { try $0.reorder(everyRoutine(showing: order)) }
    }

    private func move(from offsets: IndexSet, to destination: Int) {
        var order = routines
        order.move(fromOffsets: offsets, toOffset: destination)
        perform(showingErrorsOn: offsets.first.map { routines[$0] }) { try $0.reorder(everyRoutine(showing: order)) }
    }

    /// Reordering takes every routine, so those of plans keep their places.
    private func everyRoutine(showing order: [Routine]) -> [Routine] {
        let shown = Set(order.map(\.id))
        var next = order.makeIterator()
        return allRoutines.map { shown.contains($0.id) ? next.next() ?? $0 : $0 }
    }

    private func duplicate(_ routine: Routine) {
        perform(showingErrorsOn: routine) { store in
            do { try store.duplicate(routine) } catch is SaveError { throw RoutineNotCreatedError() }
        }
    }

    private func delete(_ routine: Routine) {
        // The row disappears even when saving fails, so a neighbor shows the error.
        let index = routines.firstIndex { $0 === routine } ?? 0
        let neighbor = routines.indices.contains(index + 1) ? routines[index + 1] : routines.dropLast().last
        perform(showingErrorsOn: neighbor) { try $0.delete(routine) }
    }

    private func perform(showingErrorsOn routine: Routine?, _ change: (RoutineStore) throws -> Void) {
        errorRowID = routine?.id
        do {
            try withAnimation { try change(RoutineStore(context: context)) }
        } catch {
            self.error = error
        }
    }

    private func error(for id: UUID?) -> Binding<(any Error)?> {
        Binding(get: { errorRowID == id ? error : nil }, set: { if errorRowID == id { error = $0 } })
    }
}

#if DEBUG
#Preview("Routines", traits: .sampleData) {
    NavigationStack {
        List { RoutineListSection(sheet: .constant(nil)) { _ in } }
            .navigationTitle("Workout")
    }
}
#endif
