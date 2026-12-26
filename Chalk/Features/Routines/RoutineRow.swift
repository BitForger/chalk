import ChalkCore
import SwiftData
import SwiftUI

/// One routine in the list: tap for the details, or start it right away.
struct RoutineRow: View {
    let routine: Routine
    /// `nil` when the routine is already first or last.
    let moveUp: (() -> Void)?
    let moveDown: (() -> Void)?
    let onOpen: () -> Void
    let onEdit: () -> Void
    let onStart: () -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.confirm) private var confirm

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Button(action: onOpen) {
                RoutineRowLabel(routine: routine)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows the exercises")

            Button(action: onStart) {
                Text("Start").frame(minHeight: 30)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .fontWeight(.semibold)
            .accessibilityLabel("Start \(routine.name)")
            .accessibilityInputLabels(["Start \(routine.name)", "Start"])
        }
        .swipeActions(edge: .trailing) {
            // Not a destructive role: that would remove the row before the user confirms.
            Button("Delete", systemImage: "trash", action: requestDelete)
                .tint(.red)
            Button("Edit", systemImage: "pencil", action: onEdit)
                .tint(.orange)
        }
        .swipeActions(edge: .leading) {
            Button("Duplicate", systemImage: "plus.square.on.square", action: onDuplicate)
                .tint(.indigo)
        }
        .contextMenu {
            Button("Start", systemImage: "play", action: onStart)
            Button("Edit", systemImage: "pencil", action: onEdit)
            Button("Duplicate", systemImage: "plus.square.on.square", action: onDuplicate)
            if let moveUp { Button("Move Up", systemImage: "arrow.up", action: moveUp) }
            if let moveDown { Button("Move Down", systemImage: "arrow.down", action: moveDown) }
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive, action: requestDelete)
        }
    }

    private func requestDelete() {
        confirm(
            Text("Delete “\(routine.name)”?"), message: Text("Workouts you did with it stay in your history."),
            button: "Delete Routine", action: onDelete)
    }
}
