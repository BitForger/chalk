import ChalkCore
import SwiftUI

/// Sets for each muscle over the last four weeks, most first.
struct MuscleBalanceCard: View {
    let muscles: [MuscleSets]

    @Environment(\.dynamicTypeSize) private var typeSize

    private var untrained: [String] {
        let trained = Set(muscles.map(\.muscle))
        return Muscle.allCases.filter { !trained.contains($0) }.map(\.name)
    }

    var body: some View {
        HomeCard(title: "Muscle Balance") {
            if let most = muscles.first?.sets {
                Text("Completed sets in the last 4 weeks, by main muscle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                // The name speaks for its whole row, so VoiceOver stops once per muscle.
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    ForEach(muscles) { item in
                        let bar = MuscleBar(fraction: Double(item.sets) / Double(most))
                        GridRow {
                            Text(item.muscle.name)
                                .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, alignment: .leading)
                                .accessibilityValue(item.sets.inflected(.set))
                            if !typeSize.isAccessibilitySize { bar }
                            Text(item.sets, format: .number)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .gridColumnAlignment(.trailing)
                                .accessibilityHidden(true)
                        }
                        // Large text leaves no room beside the name.
                        if typeSize.isAccessibilitySize { bar }
                    }
                }
                .font(.subheadline)
                if !untrained.isEmpty {
                    Text("Not trained: \(untrained.formatted(.list(type: .and)))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("No sets with a known muscle in the last 4 weeks.").foregroundStyle(.secondary)
            }
        }
    }
}

private struct MuscleBar: View {
    /// Share of the longest bar, from 0 to 1.
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4)
                .fill(.tint)
                .frame(width: max(2, proxy.size.width * fraction))
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}
