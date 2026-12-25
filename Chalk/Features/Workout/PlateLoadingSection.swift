import ChalkCore
import SwiftUI

/// The answer: a drawing of one stack of plates and the same in words.
struct PlateLoadingSection: View {
    let loading: PlateCalculator.Loading
    let target: Double
    let barWeight: Double
    let unit: WeightUnit
    var style: PlateLoading = .bar

    var body: some View {
        Section {
            VStack {
                Text(PlateCalculatorSheet.label(target, unit)).font(.title.bold())
                if loading.perSide.isEmpty {
                    Text(style == .bar && barWeight > 0 ? "Just the bar" : "No plates").font(.headline)
                } else {
                    PlateStackDrawing(plates: loading.perSide, heaviest: unit.commonPlates[0])
                        .accessibilityHidden(true)
                    Text(style == .single ? "Plates: \(perSide)" : "Each side: \(perSide)").font(.headline)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        } footer: {
            if loading.missing < -0.01 {
                let excess = PlateCalculatorSheet.label(-loading.missing, unit)
                Text(style == .bar
                    ? "The bar alone is \(excess) heavier than this weight."
                    : "The starting weight is \(excess) more than this weight.")
            } else if !loading.isExact {
                Text("Closest without going over is \(PlateCalculatorSheet.label(loading.total, unit)). \(PlateCalculatorSheet.label(loading.missing, unit)) cannot be loaded with these plates.")
            }
        }
    }

    /// `2 × 25, 10`
    private var perSide: String {
        Dictionary(grouping: loading.perSide, by: \.self)
            .sorted { $0.key > $1.key }
            .map { plate, all in
                let weight = PlateCalculatorSheet.label(plate, unit)
                return all.count > 1 ? "\(all.count) × \(weight)" : weight
            }
            .formatted(.list(type: .and, width: .narrow))
    }
}
