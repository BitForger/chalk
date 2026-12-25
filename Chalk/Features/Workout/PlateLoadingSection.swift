import ChalkCore
import SwiftUI

/// The answer: a drawing of one stack of plates and the same in words.
struct PlateLoadingSection: View {
    let load: PlateLoad

    var body: some View {
        let loading = load.loading
        let unit = load.unit
        Section {
            VStack {
                Text(PlateCalculatorSheet.label(load.target, unit)).font(.title.bold())
                PlateStackDrawing(plates: loading.perSide, unit: unit, base: load.hasBar ? .bar : .peg)
                if loading.perSide.isEmpty {
                    Text(load.hasBar ? "Just the bar" : "No plates").font(.headline)
                } else {
                    Text(load.style == .single ? "Plates: \(load.plateList)" : "Each side: \(load.plateList)")
                        .font(.headline)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        } footer: {
            if loading.missing < -0.01 {
                let excess = PlateCalculatorSheet.label(-loading.missing, unit)
                Text(load.style == .bar
                    ? "The bar alone is \(excess) heavier than this weight."
                    : "The starting weight is \(excess) more than this weight.")
            } else if !loading.isExact {
                Text("Closest without going over is \(PlateCalculatorSheet.label(loading.total, unit)). \(PlateCalculatorSheet.label(loading.missing, unit)) cannot be loaded with these plates.")
            }
        }
    }
}
