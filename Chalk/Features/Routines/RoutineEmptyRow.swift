import SwiftUI

/// Explains routines when there are none. Sized for a list row.
struct RoutineEmptyRow: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("No Routines Yet")
                .font(.headline)
            Text("Save the exercises and sets you do often, then start them with one tap.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
