import ChalkCore
import SwiftUI

/// What to load for a set, small at the bottom of the screen. A tap opens the calculator.
///
/// A view of its own, so typing a weight redraws only this.
struct PlateButton: View {
    let set: WorkoutSet
    let exerciseID: String
    let style: PlateLoading
    let editor: WorkoutEditor
    let onShowPlates: (PlateCalculatorTarget) -> Void

    @Environment(PlateSettings.self) private var plates

    var body: some View {
        let kilograms = editor.plateKilograms(for: set)
        let load = plates.load(
            kilograms: kilograms ?? 0, style: style, exerciseID: exerciseID, unit: editor.format.weightUnit)
        Button {
            editor.flush()
            onShowPlates(PlateCalculatorTarget(kilograms: kilograms ?? 0, style: style, exerciseID: exerciseID))
        } label: {
            HStack(spacing: 8) {
                PlateStackDrawing(
                    // No sleeve holds more than this. A mistyped weight must not draw thousands while typing.
                    plates: Array(load.loading.perSide.prefix(20)), unit: load.unit, base: load.hasBar ? .bar : .peg,
                    size: .mini)
                Text(kilograms == nil ? String(localized: "Plates") : load.shortSummary)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .layoutPriority(1)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(kilograms == nil ? String(localized: "Plates, \(PlateLoad.prompt)") : load.spoken)
        .accessibilityHint("Opens the plate calculator")
    }
}
