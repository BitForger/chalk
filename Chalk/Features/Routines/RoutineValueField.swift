import SwiftUI

/// A number box. It shows `text`, and reports back only what the user really types,
/// so a rounded display never overwrites the exact stored value.
struct RoutineValueField: View {
    let label: LocalizedStringKey
    let text: String
    var placeholder = "–"
    var keyboard = UIKeyboardType.decimalPad
    var reshape: (String) -> String = { $0 }
    let field: RoutineField
    let focus: FocusState<RoutineField?>.Binding
    let onEdit: (String) -> Void

    @ScaledMetric private var maxWidth = 140.0
    /// What the user has typed since the field got focus. `nil` when they have not changed anything.
    @State private var typed: String?

    var body: some View {
        TextField(label, text: Binding(get: { typed ?? text }, set: edit), prompt: Text(verbatim: placeholder))
            .keyboardType(keyboard)
            .multilineTextAlignment(.center)
            .monospacedDigit()
            .focused(focus, equals: field)
            .frame(minWidth: 40, maxWidth: maxWidth, minHeight: 44)
            .background(.fill.tertiary, in: .rect(cornerRadius: 8))
            .accessibilityLabel(label)
            .onChange(of: focus.wrappedValue) {
                if focus.wrappedValue != field { typed = nil }
            }
    }

    private func edit(_ new: String) {
        guard new != typed ?? text else { return }
        let shaped = reshape(new)
        typed = shaped
        onEdit(shaped)
    }
}
