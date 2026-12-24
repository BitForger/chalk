import ChalkCore
import Foundation

/// Converts stored values to the user's units and formats them.
struct Quantity: Equatable {
    enum Kind { case weight, volume, reps, duration, distance }

    let kind: Kind
    let weightUnit: WeightUnit
    var locale: Locale = .current

    /// Kilometres or miles, following the region. The UK uses miles.
    private var distanceUnit: UnitLength { locale.measurementSystem == .metric ? .kilometers : .miles }

    /// The number to plot.
    func plotted(_ stored: Double) -> Double {
        switch kind {
        case .weight, .volume: weightUnit.value(fromKilograms: stored)
        case .reps, .duration: stored
        case .distance: Measurement(value: stored, unit: UnitLength.meters).converted(to: distanceUnit).value
        }
    }

    /// Number and unit: `102.5 kg`, `12 reps`, `25:00`, `5 km`.
    func string(_ stored: Double) -> String {
        let value = plotted(stored)
        switch kind {
        case .weight:
            return "\(number(value, digits: 1)) \(weightUnit.symbol)"
        case .volume:
            return "\(number(value, digits: 0)) \(weightUnit.symbol)"
        case .reps:
            return Int(value).inflected(.rep)
        case .duration:
            return stored.clock
        case .distance:
            return Measurement(value: value, unit: distanceUnit).formatted(
                .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...2)))
                .locale(locale))
        }
    }

    /// A short label for a plotted value on an axis.
    func axisLabel(_ plotted: Double, largest: Double) -> String {
        if kind == .duration { return plotted.clock }
        if largest >= 10_000 { return plotted.formatted(.number.notation(.compactName).locale(locale)) }
        return number(plotted, digits: 2)
    }

    func ticks(for plotted: [Double]) -> [Double] {
        let steps = switch kind {
        case .duration: AxisTicks.timeSteps
        case .distance: AxisTicks.decimalSteps(from: 0.1)
        case .weight, .volume, .reps: AxisTicks.decimalSteps(from: 1)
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
