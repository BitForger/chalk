import ChalkCore
import SwiftUI

/// Creates or edits a custom exercise. Present it as a sheet.
struct ExerciseEditorView: View {
    private let original: ExerciseDraft
    private let onSave: (ExerciseDefinition) -> Void

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ExerciseDraft
    @State private var isConfirmingDiscard = false
    @State private var error: (any Error)?
    @FocusState private var isNameFocused: Bool

    init(draft: ExerciseDraft, onSave: @escaping (ExerciseDefinition) -> Void = { _ in }) {
        original = draft
        self.onSave = onSave
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $draft.name)
                        .focused($isNameFocused)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                } footer: {
                    if let duplicate = draft.duplicate(in: library) {
                        DuplicateNameWarning(name: duplicate.name, isHidden: library.isHidden(duplicate.id))
                    }
                }
                Section {
                    Picker("Equipment", selection: $draft.equipment) {
                        ForEach(Equipment.allCases) { Text($0.name).tag($0) }
                    }
                    Picker("Tracks", selection: $draft.tracking) {
                        ForEach(TrackingStyle.allCases) { Text($0.exerciseTrackingTitle).tag($0) }
                    }
                } footer: {
                    Text("What you fill in for each set.")
                }
                Section("Muscles") {
                    NavigationLink {
                        MusclePicker(title: "Primary Muscles", selection: $draft.primaryMuscles)
                    } label: {
                        LabeledContent("Primary", value: summary(of: draft.primaryMuscles))
                    }
                    NavigationLink {
                        MusclePicker(
                            title: "Secondary Muscles", selection: $draft.secondaryMuscles,
                            excluded: draft.primaryMuscles)
                    } label: {
                        LabeledContent("Secondary", value: summary(of: draft.definition.secondaryMuscles))
                    }
                }
                Section {
                    TextField("How to do it", text: $draft.instructions, axis: .vertical)
                        .lineLimit(3...)
                } header: {
                    Text("Instructions")
                } footer: {
                    Text("Put each step on its own line.")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(draft.isNew ? "New Exercise" : "Edit Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if draft == original { dismiss() } else { isConfirmingDiscard = true }
                    }
                    .confirmationDialog(
                        "Discard your changes?", isPresented: $isConfirmingDiscard, titleVisibility: .visible
                    ) {
                        Button("Discard Changes", role: .destructive) { dismiss() }
                        Button("Keep Editing", role: .cancel) {}
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!draft.isValid)
                }
            }
            .interactiveDismissDisabled(draft != original)
            .errorAlert($error)
            .onAppear { if draft.isNew && draft.name.isEmpty { isNameFocused = true } }
        }
    }

    private func summary(of muscles: [Muscle]) -> String {
        muscles.isEmpty ? String(localized: "None") : muscles.muscleNames
    }

    private func save() {
        do {
            let saved = try library.saveCustom(draft.definition)
            onSave(saved)
            dismiss()
        } catch {
            self.error = error
        }
    }
}

private struct DuplicateNameWarning: View {
    let name: String
    let isHidden: Bool

    var body: some View {
        Label {
            if isHidden {
                Text("“\(name)” already exists, but it is hidden. You can still save this one.")
            } else {
                Text("“\(name)” already exists. You can still save this one.")
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }
}

private struct MusclePicker: View {
    let title: LocalizedStringKey
    @Binding var selection: [Muscle]
    var excluded: [Muscle] = []

    var body: some View {
        List(Muscle.allCases.filter { !excluded.contains($0) }) { muscle in
            let isSelected = selection.contains(muscle)
            Button {
                if isSelected { selection.removeAll { $0 == muscle } } else { selection.append(muscle) }
            } label: {
                HStack {
                    Text(muscle.name)
                        .foregroundStyle(Color.primary)
                    Spacer()
                    Image(systemName: "checkmark")
                        .opacity(isSelected ? 1 : 0)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview(traits: .sampleData) {
    ExerciseEditorView(draft: ExerciseDraft(name: "Barbell Squat"))
}
