import ChalkCore
import SwiftUI

extension MuscleLoad.Level {
    /// The sets this shade stands for, as the legend words them. Only the last one says "sets".
    var range: String {
        switch self {
        case .none: String(localized: "No sets")
        case .light: String(localized: "under 3")
        case .moderate: String(localized: "3–5½")
        case .high: String(localized: "6–8½")
        case .veryHigh: String(localized: "9+ sets")
        }
    }

    /// For where the legend does not stand beside it to give the unit.
    var rangeWithUnit: String {
        switch self {
        case .none, .veryHigh: range
        case .light: String(localized: "under 3 sets")
        case .moderate: String(localized: "3–5½ sets")
        case .high: String(localized: "6–8½ sets")
        }
    }
}

/// What the four shades mean. Hidden from VoiceOver, which hears the numbers instead.
struct MuscleLoadLegend: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .footnote) private var swatch = 12.0

    private let levels: [MuscleLoad.Level] = [.light, .moderate, .high, .veryHigh]

    var body: some View {
        // One row, else two, else one under the other.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                ForEach(levels, id: \.self) { item($0) }
            }
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                GridRow { item(.light); item(.moderate) }
                GridRow { item(.high); item(.veryHigh) }
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(levels, id: \.self) { item($0) }
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private func item(_ level: MuscleLoad.Level) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: swatch / 4)
                .fill(MuscleShading(colorScheme: colorScheme, contrast: contrast).color(level))
                .frame(width: swatch, height: swatch)
            Text(level.range).lineLimit(1)
        }
    }
}

#Preview {
    MuscleLoadLegend().padding()
}

#Preview("Largest text, dark") {
    MuscleLoadLegend().padding().dynamicTypeSize(.accessibility5).preferredColorScheme(.dark)
}
