import ChalkCore
import Foundation

/// Converts stored values to the user's units and formats them.
struct Quantity: Equatable {
    enum Kind {
        /// A weight that was lifted, shown exactly as it was logged.
        case weight
        /// A calculated weight, rounded more.
        case estimatedWeight
        case volume, reps, duration, distance
    }

    let kind: Kind
    let weightUnit: WeightUnit
    var locale: Locale = .current

    /// The longest distance on a chart, which decides the unit for all of it.
    var longestDistance = Double.infinity

    /// Kilometres or miles, following the region, and metres or yards for carries and sprints. The UK uses miles.
    private func distanceUnit(for meters: Double) -> UnitLength {
        locale.measurementSystem == .metric
            ? (meters < 1000 ? .meters : .kilometers) : (meters < 400 ? .yards : .miles)
    }

    /// The number to plot.
    func plotted(_ stored: Double) -> Double {
        switch kind {
        case .weight, .estimatedWeight, .volume: weightUnit.value(fromKilograms: stored)
        case .reps, .duration: stored
        case .distance: Measurement(value: stored, unit: UnitLength.meters)
            .converted(to: distanceUnit(for: longestDistance)).value
        }
    }

    /// Number and unit: `102.5 kg`, `12 reps`, `25:00`, `5 km`.
    func string(_ stored: Double) -> String {
        switch kind {
        case .weight:
            return weightUnit.string(fromKilograms: stored)
        case .estimatedWeight:
            return "\(number(plotted(stored), digits: 1)) \(weightUnit.symbol)"
        case .volume:
            return "\(number(plotted(stored), digits: 0)) \(weightUnit.symbol)"
        case .reps:
            return Int(stored).inflected(.rep)
        case .duration:
            return stored.clock
        case .distance:
            return Measurement(value: stored, unit: UnitLength.meters).converted(to: distanceUnit(for: stored)).formatted(
                .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...2)))
                .locale(locale))
        }
    }

    /// A short label for a plotted value on an axis.
    func axisLabel(_ plotted: Double, ticks: [Double]) -> String {
        if kind == .duration { return plotted.clock }
        // Only when the steps are whole thousands, or neighbouring labels would round to the same text.
        if ticks.count > 1, let last = ticks.last, last >= 10_000, ticks[1] - ticks[0] >= 1000 { return plotted.formatted(.number.notation(.compactName).locale(locale)) }
        return number(plotted, digits: 2)
    }

    func ticks(for plotted: [Double]) -> [Double] {
        let steps = switch kind {
        case .duration: AxisTicks.timeSteps
        case .distance: AxisTicks.decimalSteps(from: longestDistance < 400 ? 1 : 0.1)
        case .weight, .estimatedWeight, .volume, .reps: AxisTicks.decimalSteps(from: 1)
        }
        return AxisTicks.enclosing(plotted, steps: steps)
    }

    private func number(_ value: Double, digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(0...digits)).locale(locale))
    }
}

extension Int {
    /// The number with a noun in the right form: `1 rep`, `5 reps`.
    func inflected(_ noun: CountedNoun) -> String {
        let text: AttributedString = switch noun {
        case .rep: AttributedString(localized: "^[\(self) rep](inflect: true)")
        case .set: AttributedString(localized: "^[\(self) set](inflect: true)")
        case .week: AttributedString(localized: "^[\(self) week](inflect: true)")
        case .workout: AttributedString(localized: "^[\(self) workout](inflect: true)")
        }
        return String(text.characters)
    }
}

enum CountedNoun { case rep, set, week, workout }
