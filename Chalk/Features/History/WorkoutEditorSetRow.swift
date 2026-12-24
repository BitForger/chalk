import ChalkCore
import SwiftUI

/// One set in the workout editor. The label opens a menu with type, effort and delete.
struct WorkoutEditorSetRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Keeps the number columns lined up under each other.
    @ScaledMetric private var nameWidth = 96
    @Binding var set: SetDraft
    let name: String
    let style: TrackingStyle
    let weightUnit: WeightUnit
    let distanceUnit: DistanceUnit
    let isTyping: FocusState<Bool>.Binding
    let onRemove: () -> Void

    var body: some View {
        // Distance and time need three fields, too many beside the name.
        let isStacked = typeSize >= .xxxLarge || style == .distanceAndDuration
        let layout = isStacked ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        let fields = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        layout {
            Menu {
                Picker("Type", selection: $set.kind) {
                    ForEach(SetKind.allCases) { Text($0.name) }
                }
                Picker("RPE", selection: $set.rpe) {
                    Text("None").tag(Double?.none)
                    ForEach(efforts, id: \.self) { effort in
                        Text(effort, format: .number.precision(.fractionLength(0...1))).tag(Double?.some(effort))
                    }
                }
                .pickerStyle(.menu)
                Button("Delete Set", systemImage: "trash", role: .destructive, action: onRemove)
            } label: {
                VStack(alignment: .leading) {
                    HStack(spacing: 4) {
                        Text(name)
                        Image(systemName: "chevron.up.chevron.down")
                            .imageScale(.small)
                            .accessibilityHidden(true)
                    }
                    if let caption {
                        Text(caption)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(minWidth: nameWidth, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .accessibilityHint("Changes the set type and RPE")
            if !isStacked { Spacer(minLength: 0) }
            fields {
                switch style {
                case .weightAndReps, .bodyweightReps:
                    SetNumberField(
                        style == .weightAndReps ? "Weight" : "Added weight", unit: weightUnit.symbol,
                        number: $set.weight, isTyping: isTyping)
                    SetNumberField(
                        "Reps", unit: String(localized: "reps"), number: $set.reps, isWhole: true, isTyping: isTyping)
                case .duration:
                    time
                case .distanceAndDuration:
                    SetNumberField("Distance", unit: distanceUnit.symbol, number: $set.distance, isTyping: isTyping)
                    time
                }
            }
        }
        .swipeActions(edge: .trailing) {
            // Not `.destructive`: that role removes the row even when the editor asks first.
            Button("Delete", systemImage: "trash", action: onRemove)
                .tint(.red)
        }
    }

    @ViewBuilder private var time: some View {
        SetNumberField("Minutes", unit: String(localized: "min"), number: $set.minutes, isWhole: true, isTyping: isTyping)
        SetNumberField("Seconds", unit: String(localized: "sec"), number: $set.seconds, isWhole: true, isTyping: isTyping)
    }

    private var caption: String? {
        var parts: [String] = []
        if set.kind == .drop || set.kind == .failure { parts.append(set.kind.name) }
        if let rpe = set.rpe {
            parts.append(String(localized: "RPE \(rpe.formatted(.number.precision(.fractionLength(0...1))))"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// 10 down to 1 in half steps, plus an imported value that lies between them.
    private var efforts: [Double] {
        let steps = stride(from: 10, through: 1, by: -0.5).map { $0 }
        guard let rpe = set.rpe, !steps.contains(rpe) else { return steps }
        return (steps + [rpe]).sorted(by: >)
    }
}

private struct SetNumberField: View {
    let name: LocalizedStringKey
    let unit: String
    @Binding var number: NumberDraft
    let isWhole: Bool
    let isTyping: FocusState<Bool>.Binding
    @FocusState private var isFocused: Bool

    init(
        _ name: LocalizedStringKey, unit: String, number: Binding<NumberDraft>, isWhole: Bool = false,
        isTyping: FocusState<Bool>.Binding
    ) {
        self.name = name
        self.unit = unit
        _number = number
        self.isWhole = isWhole
        self.isTyping = isTyping
    }

    var body: some View {
        HStack(spacing: 4) {
            TextField(name, text: $number.text, prompt: Text(verbatim: "–"))
                .keyboardType(isWhole ? .numberPad : .decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .focused(isTyping)
                .focused($isFocused)
                .frame(minWidth: 36, minHeight: 44)
            Text(unit)
                .foregroundStyle(.secondary)
                .fixedSize()
                .accessibilityHidden(true)
        }
        // Tapping the unit works too, which makes the target larger.
        .contentShape(.rect)
        .onTapGesture { isFocused = true }
    }
}
