import ChalkCore
import SwiftUI

/// The answer: a drawing of one side of the bar and the same in words.
struct PlateLoadingSection: View {
    let loading: PlateCalculator.Loading
    let target: Double
    let barWeight: Double
    let unit: WeightUnit

    var body: some View {
        Section {
            VStack {
                Text(PlateCalculatorSheet.label(target, unit)).font(.title.bold())
                if loading.perSide.isEmpty {
                    Text(barWeight > 0 ? "Just the bar" : "No plates").font(.headline)
                } else {
                    PlateStackDrawing(plates: loading.perSide, heaviest: unit.commonPlates[0])
                        .accessibilityHidden(true)
                    Text("Each side: \(perSide)").font(.headline)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        } footer: {
            if loading.missing < -0.01 {
                Text("The bar alone is \(PlateCalculatorSheet.label(-loading.missing, unit)) heavier than this weight.")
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
