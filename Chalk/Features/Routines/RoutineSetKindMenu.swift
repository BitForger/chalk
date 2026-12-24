import ChalkCore
import SwiftUI

/// Shows the set's number or type, and changes the type.
struct RoutineSetKindMenu: View {
    @Binding var kind: SetKind
    let number: Int
    let onDelete: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Menu {
            Picker("Set Type", selection: $kind) {
                ForEach(SetKind.allCases) { Text(RoutineTargetText.name(of: $0)).tag($0) }
            }
            if let onDelete {
                Divider()
                Button("Delete Set", systemImage: "trash", role: .destructive, action: onDelete)
            }
        } label: {
            HStack(spacing: 4) {
                switch kind {
                case .working: Text(number, format: .number)
                case .warmUp: Image(systemName: "flame.fill").foregroundStyle(.orange)
                case .drop: Image(systemName: "arrow.down.right").foregroundStyle(.purple)
                case .failure: Image(systemName: "bolt.fill").foregroundStyle(.red)
                }
                if typeSize.isAccessibilitySize { Text(RoutineTargetText.name(of: kind)) }
            }
            .fontWeight(.semibold)
            .frame(minWidth: 36, minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityLabel("Set \(number) type")
        .accessibilityValue(RoutineTargetText.name(of: kind))
    }
}
