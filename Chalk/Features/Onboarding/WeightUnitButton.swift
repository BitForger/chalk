import ChalkCore
import SwiftUI

struct WeightUnitButton: View {
    let unit: WeightUnit
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(unit.title)
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Chalkboard.yellow : Chalkboard.white)
                    .accessibilityHidden(true)
            }
            .padding()
            .frame(minHeight: 60)
            .background(.white.opacity(isSelected ? 0.18 : 0.08), in: .rect(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(isSelected ? Chalkboard.yellow : .white.opacity(0.3), lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
