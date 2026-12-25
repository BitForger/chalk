import Foundation

/// The smallest jump the user's gym allows for each kind of equipment, in `unit`.
public struct WeightSteps: Codable, Hashable, Sendable {
    public let unit: WeightUnit
    /// One dumbbell.
    public var dumbbell: Double
    /// Machines and cables.
    public var machine: Double
    /// A barbell or plate-loaded machine, both sides together.
    public var barbell: Double

    /// The usual steps for a unit.
    public init(unit: WeightUnit) {
        self.unit = unit
        dumbbell = unit == .kilograms ? 2 : 5
        machine = unit == .kilograms ? 5 : 10
        barbell = unit.barbellStep
    }

    /// The step in `unit`, not in kilograms.
    public func step(for equipment: Equipment) -> Double {
        switch equipment {
        case .barbell, .ezBar, .plateLoaded: barbell
        case .machine, .cable: machine
        // Kettlebells come in fixed sizes, so there is nothing to choose.
        case .kettlebell: unit == .kilograms ? 4 : 10
        default: dumbbell
        }
    }

    /// Replaces anything that is not a usable step with the usual one.
    var repaired: WeightSteps {
        var result = self
        let usual = WeightSteps(unit: unit)
        for key in [\WeightSteps.dumbbell, \.machine, \.barbell] where !(result[keyPath: key] > 0 && result[keyPath: key].isFinite) {
            result[keyPath: key] = usual[keyPath: key]
        }
        return result
    }
}
