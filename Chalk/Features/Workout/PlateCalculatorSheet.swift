import ChalkCore
import SwiftUI

/// Which plates to put on each side of the bar.
struct PlateCalculatorSheet: View {
    let target: PlateCalculatorTarget

    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @AppStorage("plates.bar.kilograms") private var kilogramBar = 20.0
    @AppStorage("plates.bar.pounds") private var poundBar = 45.0
    /// Plates the user's gym does not have, as numbers separated by spaces.
    @AppStorage("plates.missing.kilograms") private var missingKilogramPlates = ""
    @AppStorage("plates.missing.pounds") private var missingPoundPlates = ""

    var body: some View {
        let unit = settings.weightUnit
        let bar = unit == .kilograms ? $kilogramBar : $poundBar
        let missing = unit == .kilograms ? $missingKilogramPlates : $missingPoundPlates
        let missingPlates = Set(missing.wrappedValue.split(separator: " ").compactMap { Double($0) })
        let weight = unit.value(fromKilograms: target.kilograms)
        let loading = PlateCalculator(
            barWeight: bar.wrappedValue, plates: unit.commonPlates.filter { !missingPlates.contains($0) }
        ).loading(for: weight)
        NavigationStack {
            List {
                PlateLoadingSection(loading: loading, target: weight, barWeight: bar.wrappedValue, unit: unit)
                Section {
                    Picker("Bar", selection: bar) {
                        ForEach(unit.commonBars, id: \.self) { weight in
                            Text(weight == 0 ? String(localized: "No Bar") : Self.label(weight, unit)).tag(weight)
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
