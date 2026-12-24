import ChalkCore
import SwiftData
import SwiftUI

/// One routine in the list: tap for the details, or start it right away.
struct RoutineRow: View {
    let routine: Routine
    /// `nil` when the routine is already first or last.
    let moveUp: (() -> Void)?
    let moveDown: (() -> Void)?
    let onStart: () -> Void
    /// Shown by the section, because this row is gone after deleting.
    @Binding var error: (any Error)?

    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isShowingDetail = false
    @State private var isEditing = false
    @State private var isConfirmingDelete = false
    @State private var startsAfterDetail = false

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Button { isShowingDetail = true } label: {
                RoutineRowLabel(routine: routine)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the exercises")
            .sheet(isPresented: $isShowingDetail, onDismiss: startIfRequested) {
                RoutineDetailView(routine: routine) { startsAfterDetail = true }
            }

            Button(action: onStart) {
                Text("Start").frame(minHeight: 30)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .fontWeight(.semibold)
            .accessibilityLabel("Start \(routine.name)")
            .accessibilityInputLabels(["Start \(routine.name)", "Start"])
            .sheet(isPresented: $isEditing) { RoutineEditorView(routine: routine) }
        }
        .swipeActions(edge: .trailing) {
            // Not a destructive role: that would remove the row before the user confirms.
            Button("Delete", systemImage: "trash") { isConfirmingDelete = true }
                .tint(.red)
            Button("Edit", systemImage: "pencil") { isEditing = true }
                .tint(.orange)
        }
        .swipeActions(edge: .leading) {
            Button("Duplicate", systemImage: "plus.square.on.square", action: duplicate)
                .tint(.indigo)
        }
        .contextMenu {
            Button("Start", systemImage: "play", action: onStart)
            Button("Edit", systemImage: "pencil") { isEditing = true }
            Button("Duplicate", systemImage: "plus.square.on.square", action: duplicate)
            if let moveUp { Button("Move Up", systemImage: "arrow.up", action: moveUp) }
            if let moveDown { Button("Move Down", systemImage: "arrow.down", action: moveDown) }
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
        }
        .confirmationDialog(
            "Delete “\(routine.name)”?", isPresented: $isConfirmingDelete, titleVisibility: .visible
        ) {
            Button("Delete Routine", role: .destructive, action: delete)
        } message: {
            Text("Workouts you did with it stay in your history.")
        }
    }

    /// Starts only once the sheet is gone, so the workout can present its own screen.
    private func startIfRequested() {
        guard startsAfterDetail else { return }
        startsAfterDetail = false
        onStart()
    }

    private func duplicate() {
        perform { try $0.duplicate(routine) }
    }

    private func delete() {
        perform { try $0.delete(routine) }
    }

    private func perform(_ change: (RoutineStore) throws -> Void) {
        do {
            try withAnimation { try change(RoutineStore(context: context)) }
        } catch {
            self.error = error
        }
    }
}
