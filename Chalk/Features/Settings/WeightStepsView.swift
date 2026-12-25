import ChalkCore
import SwiftUI

/// The smallest weight jump the user's gym allows, which decides how much Chalk suggests adding.
struct WeightStepsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(PlateSettings.self) private var plates

    var body: some View {
        @Bindable var settings = settings
        let unit = settings.weightUnit
        let isMetric = unit == .kilograms
        Form {
            Section {
                picker(
                    "Dumbbells", selection: $settings.weightSteps.dumbbell,
                    choices: isMetric ? [1, 2, 2.5, 4, 5] : [1, 2.5, 5, 10])
            } footer: {
                Text("The jump from one dumbbell to the next.")
            }
            Section {
                picker(
                    "Machines & Cables", selection: $settings.weightSteps.machine,
                    choices: isMetric ? [1, 2.5, 5, 7.5, 10] : [2.5, 5, 10, 15, 20])
            } footer: {
                Text("One notch on the weight stack.")
            }
            Section {
                picker(
                    "Barbells & Plate-Loaded", selection: $settings.weightSteps.barbell,
                    choices: isMetric ? [1, 2, 2.5, 5, 10] : [2, 2.5, 5, 10])
            } footer: {
                Text("The smallest plates on both sides, added together.")
            }
            Section {
                let bar = Binding(get: { plates.usualBar(unit) }, set: { plates.setUsualBar($0, unit: unit) })
                PlanPicker(title: "Usual Bar", selection: bar) {
                    BarChoices(selection: bar.wrappedValue, unit: unit)
                }
            } footer: {
                Text("Barbell exercises start with this bar. You can choose another one for an exercise in its plate calculator.")
            }
        }
        .navigationTitle("Weight Steps")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func picker(_ title: LocalizedStringKey, selection: Binding<Double>, choices: [Double]) -> some View {
        PlanPicker(title: title, selection: selection) {
            // An imported or older value may not be one of the choices.
            ForEach(Set(choices + [selection.wrappedValue]).sorted(), id: \.self) { value in
                Text(verbatim: "\(value.formatted()) \(settings.weightUnit.symbol)").tag(value)
            }
        }
    }
}

#Preview(traits: .sampleData) {
    NavigationStack { WeightStepsView() }
}
