import ChalkCore
import SwiftUI

/// Sets for each muscle over the last four weeks, on the body and as bars.
struct MuscleSetsSection: View {
    let muscles: [MuscleSets]

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsAll = false

    private static let shortCount = 6

    private var untrained: [String] {
        let trained = Set(muscles.map(\.muscle))
        return Muscle.allCases.filter { !trained.contains($0) }.map(\.name)
    }

    /// Shaded like a single workout, by the sets of an average week.
    private var levels: [Muscle: MuscleLoad.Level] {
        Dictionary(uniqueKeysWithValues: muscles.map { ($0.muscle, MuscleLoad.level(forSets: Double($0.sets) / 4)) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    title
                    Spacer()
                    period
                }
                VStack(alignment: .leading) {
                    title
                    period
                }
            }
            if muscles.isEmpty {
                Text("No sets with a known muscle in the last 4 weeks.").foregroundStyle(.secondary)
            } else {
                let layout = typeSize >= .xxLarge
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                layout {
                    MuscleMapView(levels: levels).frame(height: 168).accessibilityHidden(true)
                    bars
                }
                if showsAll, !untrained.isEmpty {
                    Text("Not trained: \(untrained.formatted(.list(type: .and)))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if muscles.count > Self.shortCount || !untrained.isEmpty {
                    Button(showsAll ? "Show Less" : "Show All Muscles") { showsAll.toggle() }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: some View {
        Text("Muscles").font(.title2.bold()).accessibilityAddTraits(.isHeader)
    }

    private var period: some View {
        Text("Sets in 4 weeks").font(.subheadline).foregroundStyle(.secondary)
    }

    private var bars: some View {
        let most = Double(muscles.first?.sets ?? 1)
        // The name speaks for its whole row, so VoiceOver stops once per muscle.
        return Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 9) {
            ForEach(showsAll ? muscles[...] : muscles.prefix(Self.shortCount)) { item in
                let bar = MuscleBar(fraction: Double(item.sets) / most)
                GridRow {
                    Text(item.muscle.name)
                        .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, alignment: .leading)
                        .accessibilityValue(item.sets.inflected(.set))
                    if !typeSize.isAccessibilitySize { bar }
                    Text(item.sets, format: .number)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .gridColumnAlignment(.trailing)
                        .accessibilityHidden(true)
                }
                // Large text leaves no room beside the name.
                if typeSize.isAccessibilitySize { bar }
            }
        }
        .font(.subheadline)
    }
}

private struct MuscleBar: View {
    /// Share of the longest bar, from 0 to 1.
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(.tint).frame(width: max(8, proxy.size.width * fraction))
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}
