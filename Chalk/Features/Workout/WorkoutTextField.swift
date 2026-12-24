import SwiftUI

/// A text field that saves through the editor. Used for titles and notes.
struct WorkoutTextField: View {
    let prompt: LocalizedStringKey
    let field: WorkoutEntryField
    let stored: String
    let editor: WorkoutEditor
    let focus: FocusState<WorkoutEntryField?>.Binding

    var body: some View {
        let text = editor.text(for: field, stored: stored)
        // The setter also runs while focus is leaving, when the text already belongs to another field.
        let binding = Binding(get: { text }, set: { if focus.wrappedValue == field { editor.type($0, in: field) } })
        TextField(prompt, text: binding, axis: field == .title ? .horizontal : .vertical)
            .focused(focus, equals: field)
            .submitLabel(field == .title ? .done : .return)
            .accessibilityLabel(Text(prompt))
    }
}
