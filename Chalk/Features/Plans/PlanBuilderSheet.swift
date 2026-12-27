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
    @State private var isChoosingEquipment = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                PlanQuestion(title: "Goal") {
                    ForEach(PlanGoal.allCases) { goal in
                        PlanAnswer(title: Text(goal.title), isChosen: request.goal == goal) { request.goal = goal }
                    }
                }
                PlanQuestion(title: "Days per Week") {
                    ForEach(2...6, id: \.self) { days in
                        PlanAnswer(title: Text(days, format: .number), isChosen: request.daysPerWeek == days) {
                            request.daysPerWeek = days
                        }
                        .accessibilityLabel("\(days) days")
                    }
                }
                PlanQuestion(title: "Workout Length") {
                    ForEach([30, 45, 60], id: \.self) { minutes in
                        PlanAnswer(title: Text("\(minutes) min"), isChosen: request.minutesPerWorkout == minutes) {
                            request.minutesPerWorkout = minutes
                        }
                        .accessibilityLabel("\(minutes) minutes")
                    }
                }
                PlanQuestion(title: "Experience") {
                    ForEach(PlanExperience.allCases) { experience in
                        PlanAnswer(title: Text(experience.title), isChosen: request.experience == experience) {
                            request.experience = experience
                        }
                    }
                }
                equipment
                PlanQuestion(title: "Focus", explanation: request.focus.explanation) {
                    ForEach(PlanFocus.allCases) { focus in
                        PlanAnswer(title: Text(focus.title), isChosen: request.focus == focus) { request.focus = focus }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .answersIgnoreScrolling()
        .bottomBar {
            Button(action: showPlan) {
                Text("Show Plan").font(.headline).frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(replacing == nil ? Text("Build a Plan") : Text("Change Focus"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarStays()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", action: cancel)
            }
        }
        .navigationDestination(isPresented: $isChoosingEquipment) {
            PlanEquipmentView(equipment: $request.equipment)
        }
        .navigationDestination(isPresented: $isShowingPlan) {
            if let shown = Binding($proposal) {
                PlanPreviewView(proposal: shown, replacing: replacing, onSaved: onSaved)
            }
        }
    }

    private var equipment: some View {
        let preset = EquipmentPreset.allCases.first { $0.equipment == request.equipment }
        return PlanQuestion(title: "Equipment") {
            ForEach(EquipmentPreset.allCases) { choice in
                PlanAnswer(title: Text(choice.title), isChosen: preset == choice) { request.equipment = choice.equipment }
            }
            PlanAnswer(
                title: preset == nil ? Text(EquipmentPreset.summary(of: request.equipment)) : Text("Pick Your Own…"),
                isChosen: preset == nil
            ) { isChoosingEquipment = true }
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
