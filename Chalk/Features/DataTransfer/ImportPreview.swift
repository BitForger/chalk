import ChalkCore
import SwiftUI

/// What importing from another app would add, with a chance to correct exercise matches.
struct ImportPreview: View {
    let history: ImportedHistory
    let plan: ImportPlan
    /// The file is being read again with other units, so `history` still has the old weights.
    let isReading: Bool
    @Binding var weightUnit: WeightUnit?
    @Binding var distanceUnit: DistanceUnit?
    let onImport: ([String: ExerciseChoice], [ImportedRoutine]) -> Void

    @State private var corrections: [String: ExerciseChoice] = [:]
    @State private var declined: Set<SuggestedRoutine.ID> = []

    var body: some View {
        Form {
            Section("In This File") {
                LabeledContent("New Workouts", value: plan.newWorkouts.count, format: .number)
                if let dates = plan.dateRange { DateRangeRow(dates: dates) }
                if !plan.newRoutines.isEmpty {
                    LabeledContent("New Routines", value: plan.newRoutines.count, format: .number)
                }
                if plan.knownWorkouts > 0 {
                    LabeledContent("Already in Chalk", value: plan.knownWorkouts, format: .number)
                }
            }
            if plan.isEmpty {
                Section {
                    Label("There is nothing new to import from this file.", systemImage: "checkmark.circle")
                }
            } else {
                units
                suggestions
                exercises("New Custom Exercises", created, footer: "Chalk has no sure match for these, so it will create them. Tap one to use an existing exercise instead.")
                exercises("Matched Exercises", matched, footer: "Tap one to change the match.")
            }
            skipped
            if !plan.isEmpty {
                Section {} footer: { Text("Imported workouts are not added to Apple Health.") }
            }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Import") {
                    onImport(corrections, plan.suggestedRoutines.filter { !declined.contains($0.id) }.map(\.routine))
                }
                    .disabled(plan.isEmpty || isMissingUnit || isReading)
            }
        }
    }

    // MARK: Units

    private var isMissingUnit: Bool {
        (history.needsWeightUnit && weightUnit == nil) || (history.needsDistanceUnit && distanceUnit == nil)
    }

    @ViewBuilder private var units: some View {
        if history.needsWeightUnit || history.needsDistanceUnit {
            Section {
                if history.needsWeightUnit {
                    Picker("Weights Are In", selection: $weightUnit) {
                        if weightUnit == nil { Text("Choose").tag(WeightUnit?.none) }
                        Text("Kilograms").tag(WeightUnit?.some(.kilograms))
                        Text("Pounds").tag(WeightUnit?.some(.pounds))
                    }
                }
                if history.needsDistanceUnit {
                    Picker("Distances Are In", selection: $distanceUnit) {
                        if distanceUnit == nil { Text("Choose").tag(DistanceUnit?.none) }
                        Text("Kilometers").tag(DistanceUnit?.some(.kilometers))
                        Text("Miles").tag(DistanceUnit?.some(.miles))
                        Text("Meters").tag(DistanceUnit?.some(.meters))
                    }
                }
            } header: {
                Text("Units")
            } footer: {
                Text("This file doesn’t say which units it uses. Choose the ones you had set in \(history.source.name).")
            }
        }
    }

    // MARK: Routines

    @ViewBuilder private var suggestions: some View {
        if !plan.suggestedRoutines.isEmpty {
            Section {
                ForEach(plan.suggestedRoutines) { suggestion in
                    Toggle(isOn: Binding {
                        !declined.contains(suggestion.id)
                    } set: { isOn in
                        if isOn { declined.remove(suggestion.id) } else { declined.insert(suggestion.id) }
                    }) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(suggestion.routine.name).font(.headline)
                            Text(suggestion.routine.entries.map { name(of: $0.exerciseKey) }.formatted(.list(type: .and, width: .narrow)))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text("From ^[\(suggestion.workoutCount) recent workout](inflect: true)")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Suggested Routines")
            } footer: {
                Text("Made from your latest workouts, so you can pick up where you left off. You can change them at any time.")
            }
        }
    }

    private func name(of key: String) -> String {
        guard let exercise = plan.exercises.first(where: { $0.id == key }) else { return key }
        if case .existing(let definition) = choice(for: exercise) { return definition.name }
        return exercise.name
    }

    // MARK: Exercises

    private func choice(for exercise: ImportedExercise) -> ExerciseChoice {
        corrections[exercise.id] ?? plan.choices[exercise.id] ?? .new
    }

    private var created: [ImportedExercise] { plan.exercises.filter { choice(for: $0) == .new } }
    private var matched: [ImportedExercise] { plan.exercises.filter { choice(for: $0) != .new } }

    @ViewBuilder private func exercises(
        _ title: LocalizedStringKey, _ exercises: [ImportedExercise], footer: LocalizedStringKey
    ) -> some View {
        if !exercises.isEmpty {
            Section {
                ForEach(exercises) { exercise in
                    NavigationLink {
                        ExerciseMatchPicker(exercise: exercise, choice: choice(for: exercise)) { corrections[exercise.id] = $0 }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(exercise.name)
                            if case .existing(let definition) = choice(for: exercise) {
                                Text(definition.name).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } header: {
                Text("\(Text(title)) (\(exercises.count))")
            } footer: {
                Text(footer)
            }
        }
    }

    // MARK: Skipped rows

    @ViewBuilder private var skipped: some View {
        let reasons = SkipReason.allCases.filter { history.skipped[$0] != nil }
        if !reasons.isEmpty {
            Section {
                ForEach(reasons, id: \.self) { reason in
                    let lines = history.skipped[reason] ?? []
                    LabeledContent {
                        Text(lines.count, format: .number)
                    } label: {
                        Text(reason.title)
                        if reason.isProblem {
                            let numbers = lines.prefix(5).map(String.init).formatted(.list(type: .and)) + (lines.count > 5 ? "…" : "")
                            Text(lines.count == 1 ? "Line \(numbers)" : "Lines \(numbers)")
                        }
                    }
                }
            } header: {
                Text("Skipped")
            } footer: {
                if reasons.contains(where: \.isProblem) {
                    Text("The rest of the file is imported. To include these lines, cancel and correct them in the file first. Importing again never changes workouts already in Chalk.")
                }
            }
        }
    }
}

extension SkipReason {
    fileprivate var title: LocalizedStringKey {
        switch self {
        case .restTimer: "Rest timers"
        case .noValues: "Sets with no numbers"
        case .unreadableNumber: "A number can’t be read"
        case .unreadableDate: "The date can’t be read"
        case .noExercise: "No exercise name"
        case .wrongColumnCount: "Incomplete rows"
        case .repeated: "Repeated workouts"
        }
    }

    /// Rows that should have been sets.
    fileprivate var isProblem: Bool {
        switch self {
        case .restTimer, .noValues, .repeated: false
        case .unreadableNumber, .unreadableDate, .noExercise, .wrongColumnCount: true
        }
    }
}
