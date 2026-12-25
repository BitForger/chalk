import ChalkCore
import SwiftUI

/// Buttons above the keyboard: steps for numbers, plates for barbell weights, and Next.
struct WorkoutKeyboardBar: View {
    let editor: WorkoutEditor
    let onNext: () -> Void
    let onShowPlates: (PlateCalculatorTarget) -> Void
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            // On a line of its own: beside the buttons there is no room on most iPhones.
            RestCountdownLabel().transition(.opacity)
            HStack {
                if editor.focused?.setValue != nil {
                    Group {
                        Button { editor.step(up: false) } label: {
                            Label("Decrease", systemImage: "minus").frame(minWidth: 36, minHeight: 32)
                        }
                        Button { editor.step(up: true) } label: {
                            Label("Increase", systemImage: "plus").frame(minWidth: 36, minHeight: 32)
                        }
                    }
                    .buttonRepeatBehavior(.enabled)
                    .labelStyle(.iconOnly)
                    if let kilograms = editor.focusedPlateWeight {
                        Button { onShowPlates(PlateCalculatorTarget(kilograms: kilograms)) } label: {
                            Label("Plates", systemImage: "circle.circle").frame(minWidth: 36, minHeight: 32)
                        }
                        .labelStyle(.iconOnly)
                    }
                }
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
