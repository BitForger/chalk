import ChalkCore
import SwiftUI

/// One set in the routine editor: its type, then the targets this exercise uses.
struct RoutineSetRow: View {
    @Binding var set: RoutineDraft.ExerciseSet
    let number: Int
    let tracking: TrackingStyle
    let usesRepRange: Bool
    let focus: FocusState<RoutineField?>.Binding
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
                text: set.weightKilograms.map { RoutineInput.text(settings.weightUnit.value(fromKilograms: $0)) } ?? "",
                field: .weight(set.id), focus: focus
            ) { typed in
                set.weightKilograms = RoutineInput.decimal(typed).map(settings.weightUnit.kilograms)
            }
            unit(settings.weightUnit.symbol)
        }
    }

    private var reps: some View {
        HStack(spacing: 6) {
            RoutineValueField(
                label: usesRepRange ? "Minimum reps" : "Reps", text: set.repsLower.map(String.init) ?? "",
                keyboard: .numberPad, field: .repsLower(set.id), focus: focus
            ) { typed in
                set.repsLower = RoutineInput.count(typed)
                if !usesRepRange { set.repsUpper = set.repsLower }
            }
            if usesRepRange {
                Text(verbatim: "–").foregroundStyle(.secondary).accessibilityHidden(true)
                RoutineValueField(
                    label: "Maximum reps", text: set.repsUpper.map(String.init) ?? "",
                    keyboard: .numberPad, field: .repsUpper(set.id), focus: focus
                ) { set.repsUpper = RoutineInput.count($0) }
            }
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
