import ChalkCore
import SwiftUI

/// Which plates to put on the bar or machine.
struct PlateCalculatorSheet: View {
    let target: PlateCalculatorTarget

    @Environment(AppSettings.self) private var settings
    @Environment(PlateSettings.self) private var plates
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let unit = settings.weightUnit
        let load = plates.load(
            kilograms: target.kilograms, style: target.style, exerciseID: target.exerciseID, unit: unit)
        // What is there before any plates: the bar, or the empty machine.
        let base = Binding(
            get: { load.base },
            set: { plates.setBase($0, for: target.style, exerciseID: target.exerciseID, unit: unit) })
        NavigationStack {
            List {
                PlateLoadingSection(load: load)
                Section {
                    switch target.style {
                    case .bar:
                        Picker("Bar", selection: base) {
                            BarChoices(selection: load.base, unit: unit)
                        }
                    case .smith:
                        Picker("Smith Machine Bar", selection: base) {
                            // A saved value may not be one of the choices.
                            ForEach(Set(unit.commonSmithBars + [load.base]).sorted(by: >), id: \.self) { weight in
                                Text(Self.label(weight, unit)).tag(weight)
                            }
                        }
                    case .sides, .single:
                        Picker(target.style == .sides ? "Machine Starts At" : "Starts At", selection: base) {
                            ForEach(unit.commonStartWeights, id: \.self) { weight in
                                Text(Self.label(weight, unit)).tag(weight)
                            }
                        }
                    }
                } footer: {
                    if target.style == .smith {
                        Text("Smith machine bars vary from gym to gym. The weight is often on a label on the machine, sometimes called starting weight. Your choice is used for all Smith machine exercises.")
                    }
                }
                Section("Available Plates") {
                    ForEach(unit.commonPlates, id: \.self) { plate in
                        Toggle(Self.label(plate, unit), isOn: Binding(
                            get: { plates.isAvailable(plate, unit: unit) },
                            set: { plates.setAvailable($0, plate: plate, unit: unit) }))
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

/// The bars a picker offers.
struct BarChoices: View {
    let selection: Double
    let unit: WeightUnit

    var body: some View {
        // A saved value may not be one of the choices.
        ForEach(Set(unit.commonBars + [selection]).sorted(by: >), id: \.self) { weight in
            Text(weight == 0 ? String(localized: "No Bar") : PlateCalculatorSheet.label(weight, unit)).tag(weight)
        }
    }
}
