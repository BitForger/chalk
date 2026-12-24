import ChalkCore
import SwiftUI
import UIKit

/// One number of a set, with its earlier or target value in grey while empty.
struct SetEntryField: View {
    let value: SetEntryValue
    let set: WorkoutSet
    let suggestion: Double?
    let accessibilityName: String
    let editor: WorkoutEditor
    let focus: FocusState<WorkoutEntryField?>.Binding

    var body: some View {
        let field = WorkoutEntryField.set(set.id, value)
        let format = editor.format
        let text = editor.text(for: field, stored: format.text(value.stored(in: set), for: value))
        let suggested = format.text(suggestion, for: value)
        // The setter also runs while focus is leaving, when the text already belongs to another field.
        let binding = Binding(get: { text }, set: { if focus.wrappedValue == field { editor.type($0, in: field) } })
        TextField(accessibilityName, text: binding, prompt: Text(verbatim: suggested.isEmpty ? "–" : suggested))
            .keyboardType(keyboard)
            .autocorrectionDisabled()
            .multilineTextAlignment(.center)
            .font(.body.bold())
            .monospacedDigit()
            // Larger than this, a weight like 176.37 is cut off. Not `minimumScaleFactor`: on iOS 27 it can
            // send the layout of a text field into an endless loop.
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
            .focused(focus, equals: field)
            .onChange(of: text) { editor.tidyDraft() }
            .frame(minHeight: 44)
            .background(.fill.tertiary, in: .rect(cornerRadius: 8))
            .overlay {
                if editor.focused == field {
                    RoundedRectangle(cornerRadius: 8).stroke(.tint, lineWidth: 2)
                }
            }
            .accessibilityLabel(accessibilityName)
            .accessibilityHint(suggested.isEmpty ? "" : String(localized: "Suggested: \(suggested)"))
    }

    /// On iPad the number pads open in a popover that swallows the next tap, such as ticking the set.
    private var keyboard: UIKeyboardType {
        if UIDevice.current.userInterfaceIdiom == .pad { return .numbersAndPunctuation }
        return value == .weight || value == .distance ? .decimalPad : .numberPad
    }
}
