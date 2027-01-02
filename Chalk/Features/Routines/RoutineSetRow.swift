import ChalkCore
import SwiftUI

/// One set in the routine editor: its type, then the numbers the next workout starts with.
struct RoutineSetRow: View {
    @Binding var set: RoutineDraft.ExerciseSet
    let number: Int
    let tracking: TrackingStyle
    let focus: FocusState<RoutineField?>.Binding
    let onReps: (Int?) -> Void
    /// `nil` for the only set.
    let onDelete: (() -> Void)?

    @Environment(AppSettings.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            RoutineSetKindMenu(kind: $set.kind, number: number, onDelete: onDelete)
            switch tracking {
            case .weightAndReps, .bodyweightReps:
                weight
                reps
            case .duration:
                duration
            case .distanceAndDuration:
                distance
                duration
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Set \(number)")
    }

    private var weight: some View {
        HStack(spacing: 6) {
            if tracking == .bodyweightReps { Text(verbatim: "+").foregroundStyle(.secondary).accessibilityHidden(true) }
            RoutineValueField(
                label: tracking == .bodyweightReps ? "Added weight" : "Weight",
                text: set.startWeightKilograms.map { RoutineInput.text(settings.weightUnit.value(fromKilograms: $0)) } ?? "",
                field: .weight(set.id), focus: focus
            ) { typed in
                set.startWeightKilograms = RoutineInput.decimal(typed).map(settings.weightUnit.kilograms)
            }
            unit(settings.weightUnit.symbol)
        }
    }

    private var reps: some View {
        HStack(spacing: 6) {
            RoutineValueField(
                label: "Reps", text: set.startReps.map(String.init) ?? "", keyboard: .numberPad,
                field: .reps(set.id), focus: focus
            ) { onReps(RoutineInput.count($0)) }
            unit(String(localized: "reps"))
        }
    }

    private var duration: some View {
        HStack(spacing: 6) {
            RoutineValueField(
                label: "Time", text: set.durationSeconds?.clock ?? "", placeholder: "0:00",
                keyboard: .numberPad, reshape: RoutineInput.clock(typed:), field: .duration(set.id), focus: focus
            ) { set.durationSeconds = RoutineInput.seconds(clock: $0) }
        }
    }

    private var distance: some View {
        HStack(spacing: 6) {
            RoutineValueField(
                label: "Distance",
                text: set.distanceMeters.map { RoutineInput.text(RoutineTargetText.value(ofMeters: $0)) } ?? "",
                field: .distance(set.id), focus: focus
            ) { typed in
                set.distanceMeters = RoutineInput.decimal(typed).map(RoutineTargetText.meters)
            }
            unit(RoutineInput.distanceUnit().symbol)
        }
    }

    private func unit(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize()
    }
}
