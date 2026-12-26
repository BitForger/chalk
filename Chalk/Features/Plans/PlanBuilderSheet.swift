import ChalkCore
import SwiftUI

/// Asks a few questions, shows the plan they make and saves it. Present it as a sheet.
struct PlanBuilderSheet: View {
    /// The plan to write over. `nil` makes a new one.
    private let replacing: TrainingPlan?
    private let onReplaced: () -> Void

    @Environment(\.dismiss) private var dismiss
    /// The answers are kept only while the sheet is open.
    @State private var request: PlanRequest
    @State private var proposal: PlanProposal?
    /// The proposal as it was built, to tell whether the user changed it.
    @State private var built: PlanProposal?

    init(replacing: TrainingPlan? = nil, onReplaced: @escaping () -> Void = {}) {
        self.replacing = replacing
        self.onReplaced = onReplaced
        _request = State(initialValue: Self.startingRequest(for: replacing))
    }

    /// The plan's own answers. For one without any, such as an imported plan, its number of days and the usual rest.
    private static func startingRequest(for plan: TrainingPlan?) -> PlanRequest {
        if let request = plan?.request { return request }
        var request = PlanRequest()
        request.equipment = EquipmentPreset.fullGym.equipment
        if let plan, !plan.wasDeleted { request.daysPerWeek = min(max(plan.routineIDs.count, 2), 6) }
        return request
    }

    private var isEdited: Bool { proposal != built }

    var body: some View {
        NavigationStack {
            PlanQuestionsForm(
                request: $request, proposal: $proposal, built: $built, replacing: replacing,
                onSaved: {
                    onReplaced()
                    dismiss()
                },
                onClose: { dismiss() })
        }
        .confirmationHost()
        .interactiveDismissDisabled(isEdited)
    }
}

/// The questions. Its own view so that it asks through the sheet's `confirmationHost()`.
private struct PlanQuestionsForm: View {
    @Binding var request: PlanRequest
    @Binding var proposal: PlanProposal?
    @Binding var built: PlanProposal?
    let replacing: TrainingPlan?
    let onSaved: () -> Void
    let onClose: () -> Void

    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.confirm) private var confirm
    @State private var isShowingPlan = false

    var body: some View {
        Form {
            Section {
                PlanPicker(title: "Goal", selection: $request.goal) {
                    ForEach(PlanGoal.allCases) { Text($0.title).tag($0) }
                }
                PlanPicker(title: "Days per Week", selection: $request.daysPerWeek) {
                    ForEach(2...6, id: \.self) { Text("\($0) days").tag($0) }
                }
                PlanPicker(title: "Workout Length", selection: $request.minutesPerWorkout) {
                    ForEach([30, 45, 60], id: \.self) { Text("\($0) minutes").tag($0) }
                }
                PlanPicker(title: "Experience", selection: $request.experience) {
                    ForEach(PlanExperience.allCases) { Text($0.title).tag($0) }
                }
                NavigationLink {
                    PlanEquipmentView(equipment: $request.equipment)
                } label: {
                    LabeledContent("Equipment", value: EquipmentPreset.summary(of: request.equipment))
                }
            }
            Section("Focus") {
                Picker("Focus", selection: $request.focus) {
                    ForEach(PlanFocus.allCases) { focus in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(focus.title)
                            Text(focus.explanation)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .tag(focus)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        }
        .navigationTitle(replacing == nil ? Text("Build a Plan") : Text("Change Focus"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarStays()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", action: cancel)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Show Plan", action: showPlan)
            }
        }
        .navigationDestination(isPresented: $isShowingPlan) {
            if let shown = Binding($proposal) {
                PlanPreviewView(proposal: shown, replacing: replacing, onSaved: onSaved)
            }
        }
    }

    private func cancel() {
        guard proposal != built else { return onClose() }
        confirm(Text("Discard your plan?"), button: "Discard Plan", action: onClose)
    }

    private func showPlan() {
        // Going back and forth without new answers keeps what the user changed.
        if proposal?.request == request {
            isShowingPlan = true
        } else if proposal != built {
            confirm(
                Text("Replace your changes?"), message: Text("New answers make a new plan."),
                button: "Make New Plan", action: build)
        } else {
            build()
        }
    }

    /// A name the user chose, or one that came with the plan. A name made from the old answers is not kept.
    private var nameToKeep: String? {
        guard let replacing, !replacing.wasDeleted else { return nil }
        guard let old = replacing.request else { return replacing.name }
        return replacing.name == PlanBuilder().proposal(for: old, avoiding: []).name ? nil : replacing.name
    }

    private func build() {
        var made = PlanBuilder().proposal(for: request, avoiding: library.unsuggestedIDs)
        if let name = nameToKeep { made.name = name }
        built = made
        proposal = made
        isShowingPlan = true
    }
}

#Preview(traits: .sampleData) {
    PlanBuilderSheet()
}
