import ChalkCore
import SwiftUI

/// Buttons above the keyboard: plates for plate-loaded weights, Next and Done.
struct WorkoutKeyboardBar: View {
    let editor: WorkoutEditor
    let onNext: () -> Void
    let onShowPlates: (PlateCalculatorTarget) -> Void
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                if let target = editor.focusedPlateTarget {
                    Button { onShowPlates(target) } label: {
                        Label("Plates", systemImage: "circle.circle").frame(minWidth: 36, minHeight: 32)
                    }
                    .labelStyle(.iconOnly)
                }
                RestCountdownLabel()
                Spacer()
                if editor.nextField != nil {
                    Button(action: onNext) { Text("Next").frame(minHeight: 32) }
                }
                Button(action: onDone) { Text("Done").bold().frame(minHeight: 32) }
            }
        }
        .buttonStyle(.bordered)
        .lineLimit(1)
        // Larger than this, the buttons would no longer fit beside each other.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(.bar)
    }
}
