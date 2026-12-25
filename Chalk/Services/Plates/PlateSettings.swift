import ChalkCore
import Foundation
import Observation

/// What the plate calculator and the plate row of a workout know about the gym. The bar and the plates are the
/// same for every exercise; what a machine weighs empty belongs to the exercise.
@Observable
final class PlateSettings {
    @ObservationIgnored private let defaults: UserDefaults
    private var bars: [WeightUnit: Double] = [:]
    /// By exercise ID. An exercise without a value starts at 0.
    private var startWeights: [WeightUnit: [String: Double]] = [:]
    /// Plates the user's gym does not have.
    private var missing: [WeightUnit: Set<Double>] = [:]

    init(defaults: UserDefaults? = .standard) {
        let defaults = defaults ?? .standard
        self.defaults = defaults
        for unit in [WeightUnit.kilograms, .pounds] {
            bars[unit] = defaults.object(forKey: Key.bar(unit)) as? Double
            startWeights[unit] = defaults.dictionary(forKey: Key.start(unit)) as? [String: Double]
            let stored = defaults.string(forKey: Key.missing(unit)) ?? ""
            missing[unit] = Set(stored.split(separator: " ").compactMap { Double($0) })
        }
    }

    /// What weighs something before any plates go on: the bar, or the empty machine.
    func base(for style: PlateLoading, exerciseID: String, unit: WeightUnit) -> Double {
        guard style == .bar else { return startWeights[unit]?[exerciseID] ?? 0 }
        return bars[unit] ?? (unit == .kilograms ? 20 : 45)
    }

    func setBase(_ weight: Double, for style: PlateLoading, exerciseID: String, unit: WeightUnit) {
        if style == .bar {
            bars[unit] = weight
            defaults.set(weight, forKey: Key.bar(unit))
        } else {
            startWeights[unit, default: [:]][exerciseID] = weight
            defaults.set(startWeights[unit], forKey: Key.start(unit))
        }
    }

    func isAvailable(_ plate: Double, unit: WeightUnit) -> Bool { missing[unit]?.contains(plate) != true }

    func setAvailable(_ isAvailable: Bool, plate: Double, unit: WeightUnit) {
        if isAvailable {
            missing[unit, default: []].remove(plate)
        } else {
            missing[unit, default: []].insert(plate)
        }
        let stored = (missing[unit] ?? []).sorted().map { "\($0)" }.joined(separator: " ")
        defaults.set(stored, forKey: Key.missing(unit))
    }

    /// How to load `kilograms` for an exercise, in the user's unit.
    func load(kilograms: Double, style: PlateLoading, exerciseID: String, unit: WeightUnit) -> PlateLoad {
        let target = unit.value(fromKilograms: kilograms)
        let base = base(for: style, exerciseID: exerciseID, unit: unit)
        let loading = PlateCalculator(
            barWeight: base, plates: unit.commonPlates.filter { isAvailable($0, unit: unit) },
            stacks: style == .single ? 1 : 2
        ).loading(for: target)
        return PlateLoad(style: style, unit: unit, target: target, base: base, loading: loading)
    }

    private enum Key {
        static func bar(_ unit: WeightUnit) -> String { "plates.bar.\(unit.rawValue)" }
        static func start(_ unit: WeightUnit) -> String { "plates.start.exercise.\(unit.rawValue)" }
        static func missing(_ unit: WeightUnit) -> String { "plates.missing.\(unit.rawValue)" }
    }
}
