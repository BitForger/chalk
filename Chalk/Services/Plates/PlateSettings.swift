import ChalkCore
import Foundation
import Observation

/// What the plate calculator and the plate row of a workout know about the gym. The plates are the same for
/// every exercise. The bar, or what a machine weighs empty, belongs to the exercise; a barbell exercise without
/// a bar of its own uses the usual one. Smith machine exercises share one bar, since they share the machine.
@Observable
final class PlateSettings {
    @ObservationIgnored private let defaults: UserDefaults
    private var usualBars: [WeightUnit: Double] = [:]
    /// By exercise ID, or `smithMachine`. An exercise without a value follows the usual bar.
    private var bars: [WeightUnit: [String: Double]] = [:]
    /// By exercise ID. An exercise without a value starts at 0.
    private var startWeights: [WeightUnit: [String: Double]] = [:]
    /// Plates the user's gym does not have. Nil until the user changes one.
    private var missing: [WeightUnit: Set<Double>] = [:]

    /// Stands for all Smith machine exercises in `bars`, and so in backups too. Saved, so it must not change.
    private static let smithMachine = "Smith_Machine"

    init(defaults: UserDefaults? = .standard) {
        let defaults = defaults ?? .standard
        self.defaults = defaults
        for unit in [WeightUnit.kilograms, .pounds] {
            usualBars[unit] = defaults.object(forKey: Key.usualBar(unit)) as? Double
            bars[unit] = defaults.dictionary(forKey: Key.bar(unit)) as? [String: Double]
            startWeights[unit] = defaults.dictionary(forKey: Key.start(unit)) as? [String: Double]
            missing[unit] = defaults.string(forKey: Key.missing(unit))
                .map { Set($0.split(separator: " ").compactMap { Double($0) }) }
        }
    }

    /// The bar that barbell exercises start with.
    func usualBar(_ unit: WeightUnit) -> Double { usualBars[unit] ?? (unit == .kilograms ? 20 : 45) }

    func setUsualBar(_ weight: Double, unit: WeightUnit) {
        usualBars[unit] = weight
        defaults.set(weight, forKey: Key.usualBar(unit))
    }

    /// What weighs something before any plates go on: the exercise's bar, or its empty machine.
    func base(for style: PlateLoading, exerciseID: String, unit: WeightUnit) -> Double {
        switch style {
        case .bar: bars[unit]?[exerciseID] ?? usualBar(unit)
        // Smith machine exercises used to have a bar each. Those count until the shared one is chosen.
        case .smith: bars[unit]?[Self.smithMachine] ?? bars[unit]?[exerciseID] ?? usualBar(unit)
        case .sides, .single: startWeights[unit]?[exerciseID] ?? 0
        }
    }

    func setBase(_ weight: Double, for style: PlateLoading, exerciseID: String, unit: WeightUnit) {
        switch style {
        case .bar, .smith:
            bars[unit, default: [:]][style == .smith ? Self.smithMachine : exerciseID] = weight
            defaults.set(bars[unit], forKey: Key.bar(unit))
        case .sides, .single:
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
        defaults.set(Self.text(missing[unit] ?? []), forKey: Key.missing(unit))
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

    // MARK: Backups

    var record: ChalkBackup.PlateRecord {
        var record = ChalkBackup.PlateRecord()
        for unit in [WeightUnit.kilograms, .pounds] {
            record.usualBars[unit.rawValue] = usualBars[unit]
            if let bars = bars[unit], !bars.isEmpty { record.bars[unit.rawValue] = bars }
            if let weights = startWeights[unit], !weights.isEmpty { record.startWeights[unit.rawValue] = weights }
            record.missingPlates[unit.rawValue] = missing[unit]?.sorted()
        }
        return record
    }

    /// Puts back what a backup holds. A backup from before Chalk saved these changes nothing.
    /// Merging only fills in what the user has not chosen here.
    func restore(_ record: ChalkBackup.PlateRecord?, mode: RestoreMode) {
        guard let record else { return }
        let keepsCurrent = mode == .merge
        // The file may have been edited, and a weight like infinity can't be loaded.
        func isWeight(_ weight: Double) -> Bool { (0...1000).contains(weight) }
        for unit in [WeightUnit.kilograms, .pounds] {
            let name = unit.rawValue
            if !keepsCurrent || usualBars[unit] == nil {
                usualBars[unit] = record.usualBars[name].flatMap { isWeight($0) ? $0 : nil }
            }
            bars[unit] = (record.bars[name] ?? [:]).filter { isWeight($0.value) }
                .merging(keepsCurrent ? bars[unit] ?? [:] : [:]) { $1 }
            startWeights[unit] = (record.startWeights[name] ?? [:]).filter { isWeight($0.value) }
                .merging(keepsCurrent ? startWeights[unit] ?? [:] : [:]) { $1 }
            if !keepsCurrent || missing[unit] == nil {
                missing[unit] = record.missingPlates[name].map { Set($0).intersection(unit.commonPlates) }
            }
            save(unit)
        }
    }

    private func save(_ unit: WeightUnit) {
        // Setting nil removes the key, and the default applies again.
        defaults.set(usualBars[unit], forKey: Key.usualBar(unit))
        defaults.set(bars[unit], forKey: Key.bar(unit))
        defaults.set(startWeights[unit], forKey: Key.start(unit))
        defaults.set(missing[unit].map(Self.text), forKey: Key.missing(unit))
    }

    private static func text(_ plates: Set<Double>) -> String {
        plates.sorted().map { "\($0)" }.joined(separator: " ")
    }

    private enum Key {
        /// Saved before exercises had their own bar, so the key has no "usual" in it.
        static func usualBar(_ unit: WeightUnit) -> String { "plates.bar.\(unit.rawValue)" }
        static func bar(_ unit: WeightUnit) -> String { "plates.bar.exercise.\(unit.rawValue)" }
        static func start(_ unit: WeightUnit) -> String { "plates.start.exercise.\(unit.rawValue)" }
        static func missing(_ unit: WeightUnit) -> String { "plates.missing.\(unit.rawValue)" }
    }
}
