import ChalkCore
import Foundation

/// One weight worked out into plates, and the words for it. Weights are in `unit`.
struct PlateLoad: Equatable {
    let style: PlateLoading
    let unit: WeightUnit
    let target: Double
    /// The bar, or what the machine weighs empty.
    let base: Double
    let loading: PlateCalculator.Loading

    /// A machine has a peg and no shaft, and so has a bar that was set to "No Bar".
    var hasBar: Bool { (style == .bar || style == .smith) && base > 0 }

    /// Shown when there is no weight to work out.
    static var prompt: String { String(localized: "Enter a weight to see the plates") }

    /// A few words beside the small drawing. A weight under the bar or the empty machine reads as nothing to load.
    var shortSummary: String {
        if loading.missing > 0.01 { return String(localized: "Closest: \(label(loading.total))") }
        if loading.perSide.isEmpty { return hasBar ? String(localized: "just the bar") : String(localized: "no plates") }
        return style == .single ? String(localized: "to load") : String(localized: "each side")
    }

    /// The drawing and the line under it, for VoiceOver.
    var spoken: String {
        let weight = label(loading.total)
        guard !loading.perSide.isEmpty else {
            return switch (hasBar, loading.missing > 0.01) {
            case (true, false): String(localized: "Plates, \(weight): just the bar")
            case (true, true): String(localized: "Plates, \(weight) is the closest: just the bar")
            case (false, false): String(localized: "Plates, \(weight): no plates")
            case (false, true): String(localized: "Plates, \(weight) is the closest: no plates")
            }
        }
        return switch (style == .single, loading.missing > 0.01) {
        case (false, false): String(localized: "Plates, \(weight), each side: \(plateList)")
        case (false, true): String(localized: "Plates, \(weight) is the closest, each side: \(plateList)")
        case (true, false): String(localized: "Plates, \(weight): \(plateList)")
        case (true, true): String(localized: "Plates, \(weight) is the closest: \(plateList)")
        }
    }

    /// `2 × 25 kg, 10 kg`
    var plateList: String {
        Dictionary(grouping: loading.perSide, by: \.self)
            .sorted { $0.key > $1.key }
            .map { plate, all in all.count > 1 ? "\(all.count) × \(label(plate))" : label(plate) }
            .formatted(.list(type: .and, width: .narrow))
    }

    private func label(_ weight: Double) -> String { PlateCalculatorSheet.label(weight, unit) }
}
