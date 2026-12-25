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
    var hasBar: Bool { style == .bar && base > 0 }

    /// Shown when there is no weight to work out.
    static var prompt: String { String(localized: "Enter a weight to see the plates") }

    /// One line under the drawing. A weight under the bar or the empty machine reads as nothing to load.
    var summary: String {
        Self.summary(
            weight: label(loading.total), style: style, isClosest: loading.missing > 0.01,
            isEmpty: loading.perSide.isEmpty, hasBar: hasBar)
    }

    /// The longest `summary` this exercise is likely to get, so room can be kept for it.
    var longestSummary: String {
        Self.summary(
            weight: label(888.88), style: style, isClosest: true, isEmpty: false, hasBar: hasBar)
    }

    /// The drawing and the line under it, for VoiceOver.
    var spoken: String {
        guard !loading.perSide.isEmpty else { return String(localized: "Plates, \(summary)") }
        let weight = label(loading.total)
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

    private static func summary(
        weight: String, style: PlateLoading, isClosest: Bool, isEmpty: Bool, hasBar: Bool
    ) -> String {
        if isEmpty {
            return switch (hasBar, isClosest) {
            case (true, false): String(localized: "\(weight): just the bar")
            case (true, true): String(localized: "\(weight) is the closest: just the bar")
            case (false, false): String(localized: "\(weight): no plates")
            case (false, true): String(localized: "\(weight) is the closest: no plates")
            }
        }
        return switch (style == .single, isClosest) {
        case (false, false): String(localized: "\(weight): load this on each side")
        case (false, true): String(localized: "\(weight) is the closest: load this on each side")
        case (true, false): String(localized: "\(weight): load this")
        case (true, true): String(localized: "\(weight) is the closest: load this")
        }
    }
}
