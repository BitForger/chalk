import ChalkCore
import SwiftUI

/// Which plates to put on the bar or machine.
struct PlateCalculatorSheet: View {
    let target: PlateCalculatorTarget

    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @AppStorage("plates.bar.kilograms") private var kilogramBar = 20.0
    @AppStorage("plates.bar.pounds") private var poundBar = 45.0
    /// What weighs something before any plates go on. Machines with two sides and single stacks differ, so each
    /// remembers its own.
    @AppStorage("plates.start.sides.kilograms") private var kilogramSidesStart = 0.0
    @AppStorage("plates.start.sides.pounds") private var poundSidesStart = 0.0
    @AppStorage("plates.start.single.kilograms") private var kilogramSingleStart = 0.0
    @AppStorage("plates.start.single.pounds") private var poundSingleStart = 0.0
    /// Plates the user's gym does not have, as numbers separated by spaces.
    @AppStorage("plates.missing.kilograms") private var missingKilogramPlates = ""
    @AppStorage("plates.missing.pounds") private var missingPoundPlates = ""

    var body: some View {
        let unit = settings.weightUnit
        let isKilograms = unit == .kilograms
        // What is there before any plates: the bar, or the empty machine.
        let base = switch target.style {
        case .bar: isKilograms ? $kilogramBar : $poundBar
        case .sides: isKilograms ? $kilogramSidesStart : $poundSidesStart
        case .single: isKilograms ? $kilogramSingleStart : $poundSingleStart
        }
        let missing = unit == .kilograms ? $missingKilogramPlates : $missingPoundPlates
        let missingPlates = Set(missing.wrappedValue.split(separator: " ").compactMap { Double($0) })
        let weight = unit.value(fromKilograms: target.kilograms)
        let loading = PlateCalculator(
            barWeight: base.wrappedValue, plates: unit.commonPlates.filter { !missingPlates.contains($0) },
            stacks: target.style == .single ? 1 : 2
        ).loading(for: weight)
        NavigationStack {
            List {
                PlateLoadingSection(
                    loading: loading, target: weight, barWeight: base.wrappedValue, unit: unit, style: target.style)
                Section {
                    if target.style == .bar {
                        Picker("Bar", selection: base) {
                            ForEach(unit.commonBars, id: \.self) { weight in
                                Text(weight == 0 ? String(localized: "No Bar") : Self.label(weight, unit)).tag(weight)
                            }
                        }
                    } else {
                        Picker(target.style == .sides ? "Machine Starts At" : "Starts At", selection: base) {
                            ForEach(unit.commonStartWeights, id: \.self) { weight in
                                Text(Self.label(weight, unit)).tag(weight)
                            }
                        }
                    }
                }
                Section("Available Plates") {
                    ForEach(unit.commonPlates, id: \.self) { plate in
                        Toggle(Self.label(plate, unit), isOn: Binding(
                            get: { !missingPlates.contains(plate) },
                            set: { isAvailable in
                                let new = isAvailable ? missingPlates.subtracting([plate]) : missingPlates.union([plate])
                                missing.wrappedValue = new.sorted().map { "\($0)" }.joined(separator: " ")
                            }))
                    }
                }
            }
            .navigationTitle("Plate Calculator")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    static func label(_ weight: Double, _ unit: WeightUnit) -> String {
        "\(weight.formatted(.number.precision(.fractionLength(0...2)))) \(unit.symbol)"
    }
}
