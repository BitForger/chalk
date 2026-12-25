import ChalkCore
import SwiftUI

/// Common setups, so most people need one tap. Bodyweight is always possible, so it is never listed.
enum EquipmentPreset: CaseIterable, Identifiable {
    case fullGym, dumbbells, bodyweight
    var id: Self { self }

    /// The equipment plans can use, in the order it is listed.
    static let choices: [Equipment] = [.barbell, .ezBar, .dumbbell, .machine, .cable, .kettlebell, .bands]

    var equipment: Set<Equipment> {
        switch self {
        case .fullGym: [.barbell, .ezBar, .dumbbell, .machine, .cable, .kettlebell]
        case .dumbbells: [.dumbbell]
        case .bodyweight: []
        }
    }

    var title: String {
        switch self {
        case .fullGym: String(localized: "Full Gym")
        case .dumbbells: String(localized: "Dumbbells")
        case .bodyweight: String(localized: "Bodyweight")
        }
    }

    static func summary(of equipment: Set<Equipment>) -> String {
        allCases.first { $0.equipment == equipment }?.title
            ?? choices.filter(equipment.contains).map(\.name).formatted(.list(type: .and, width: .narrow))
    }
}

/// What the user can train with.
struct PlanEquipmentView: View {
    @Binding var equipment: Set<Equipment>

    var body: some View {
        Form {
            Section("Quick Choices") {
                ForEach(EquipmentPreset.allCases) { preset in
                    Button { equipment = preset.equipment } label: {
                        HStack {
                            Text(preset.title)
                                .foregroundStyle(Color.primary)
                            Spacer()
                            if equipment == preset.equipment {
                                Image(systemName: "checkmark")
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                    .accessibilityAddTraits(equipment == preset.equipment ? .isSelected : [])
                }
            }
            Section {
                ForEach(EquipmentPreset.choices) { kind in
                    Toggle(kind.name, isOn: Binding(
                        get: { equipment.contains(kind) },
                        set: { isOn in
                            if isOn { equipment.insert(kind) } else { equipment.remove(kind) }
                        }))
                }
            } header: {
                Text("Equipment")
            } footer: {
                Text("Bodyweight exercises are always included. Some need a pull-up bar, and barbell or dumbbell exercises may need a bench.")
            }
        }
        .navigationTitle("Equipment")
        .navigationBarTitleDisplayMode(.inline)
    }
}
