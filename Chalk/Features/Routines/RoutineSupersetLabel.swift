import SwiftUI

struct RoutineSupersetLabel: View {
    let number: Int

    var body: some View {
        // Not a `Label`, which would reserve a list's icon column.
        HStack(spacing: 4) {
            Image(systemName: "link").accessibilityHidden(true)
            Text("Superset \(number)")
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.tint)
    }
}
