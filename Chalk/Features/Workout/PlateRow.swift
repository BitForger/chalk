import ChalkCore
import SwiftUI

/// What to load for the next set, above the sets of a plate-loaded exercise. A tap opens the calculator.
///
/// A view of its own, so typing a weight redraws only this. Its height never changes while sets are logged,
/// which would move the rows below from under the finger.
struct PlateRow: View {
    let exercise: WorkoutExercise
    let exerciseID: String
    let style: PlateLoading
    let editor: WorkoutEditor
    let onShowPlates: (PlateCalculatorTarget) -> Void

    @Environment(PlateSettings.self) private var plates

    var body: some View {
        let kilograms = editor.plateKilograms(for: exercise)
        let load = plates.load(
            kilograms: kilograms ?? 0, style: style, exerciseID: exerciseID, unit: editor.format.weightUnit)
        Button {
            editor.flush()
            onShowPlates(PlateCalculatorTarget(kilograms: kilograms ?? 0, style: style, exerciseID: exerciseID))
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                PlateStackDrawing(
                    // No sleeve holds more than this. A mistyped weight must not draw thousands while typing.
                    plates: Array(load.loading.perSide.prefix(20)), unit: load.unit, base: load.hasBar ? .bar : .peg,
                    size: .compact)
                ZStack(alignment: .topLeading) {
                    // Keep room for the longest wording at this text size.
                    line(load.longestSummary).hidden()
                    line(PlateLoad.prompt).hidden()
                    line(kilograms == nil ? PlateLoad.prompt : load.summary)
                }
                .font(.footnote.bold())
                .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(kilograms == nil ? String(localized: "Plates, \(PlateLoad.prompt)") : load.spoken)
        .accessibilityHint("Opens the plate calculator")
    }

    /// A list row would otherwise cut a long line off at large text sizes instead of wrapping it.
    private func line(_ text: String) -> some View {
        Text(text).fixedSize(horizontal: false, vertical: true)
    }
}
