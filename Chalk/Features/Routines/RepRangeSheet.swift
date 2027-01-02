import ChalkCore
import SwiftUI

/// Changes the rep range of one exercise in the routine editor. Its sets keep their numbers.
struct RepRangeSheet: View {
    @Binding var exercise: RoutineDraft.Exercise
    /// What the first tap starts from when the exercise has no range.
    let usual: ClosedRange<Int>

    @Environment(AppSettings.self) private var settings
    @Environment(ExerciseLibrary.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let limits = 1...100

    private var range: ClosedRange<Int>? { exercise.repRange.ordered }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    stepper("Minimum", range?.lowerBound) { range, step in
                        let lower = clamp(range.lowerBound + step)
                        return lower...max(lower, range.upperBound)
                    }
                    stepper("Maximum", range?.upperBound) { range, step in
                        let upper = clamp(range.upperBound + step)
                        return min(upper, range.lowerBound)...upper
                    }
                } footer: {
                    if settings.raisesTargets { explanation }
                }
            }
            .navigationTitle("Rep Range")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(300), .large])
    }

    @ViewBuilder private var explanation: some View {
        if library.definition(for: exercise.exerciseID)?.tracking == .bodyweightReps {
            Text("Chalk asks for one more rep each time, up to the maximum.")
        } else {
            Text("Chalk asks for one more rep each time, up to the maximum. Then it raises the weight.")
        }
    }

    private func stepper(
        _ title: LocalizedStringKey, _ value: Int?, change: @escaping (ClosedRange<Int>, Int) -> ClosedRange<Int>
    ) -> some View {
        func step(_ step: Int) {
            let new = range.map { change($0, step) } ?? usual
            exercise.repRange = .init(lower: new.lowerBound, upper: new.upperBound)
        }
        return Stepper {
            LabeledContent(title) {
                Text(verbatim: value?.formatted() ?? "–").monospacedDigit()
            }
        } onIncrement: {
            step(1)
        } onDecrement: {
            step(-1)
        }
    }

    private func clamp(_ reps: Int) -> Int { min(max(reps, Self.limits.lowerBound), Self.limits.upperBound) }
}
