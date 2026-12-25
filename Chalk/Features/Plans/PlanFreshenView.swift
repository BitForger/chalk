import ChalkCore
import SwiftData
import SwiftUI

/// The swaps that would freshen a plan, day by day, each one optional.
struct PlanFreshenView: View {
    let plan: TrainingPlan
    /// The plan's days as they were when the swaps were worked out.
    let days: [RoutineDraft]
    let freshening: PlanRefresher.Result
    /// Closes the whole sheet.
    let onSaved: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(ExerciseLibrary.self) private var library
    @State private var skipped: Set<PlanRefresher.Swap> = []
    @State private var outcome = ErrorThenAction()

    private var chosen: Set<PlanRefresher.Swap> { Set(freshening.swaps).subtracting(skipped) }

    var body: some View {
        List {
            Section {
                Text("Your main lifts stay, so progress on them carries on. New exercises start without a weight.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                let swaps = freshening.swaps.filter { $0.day == index }
                if !swaps.isEmpty {
                    Section(day.name) {
                        ForEach(swaps, id: \.self, content: row)
                    }
                }
            }
        }
        .navigationTitle("Freshen Exercises")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .disabled(chosen.isEmpty)
            }
        }
        .errorAlert($outcome)
    }

    private func row(_ swap: PlanRefresher.Swap) -> some View {
        let old = name(of: swap.oldID)
        let new = name(of: swap.newID)
        return Toggle(isOn: Binding(
            get: { !skipped.contains(swap) },
            set: { isOn in
                if isOn { skipped.remove(swap) } else { skipped.insert(swap) }
            })) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(old)
                        .foregroundStyle(.secondary)
                    Text("→ \(new)")
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Swap \(old) for \(new)")
            }
    }

    private func name(of id: String) -> String { library.definition(for: id)?.name ?? id }

    private func save() {
        let changed = freshening.days(from: days, keeping: chosen)
        outcome.attempt {
            try PlanStore(context: context).refresh(plan, days: changed)
        } then: {
            onSaved()
        }
    }
}
