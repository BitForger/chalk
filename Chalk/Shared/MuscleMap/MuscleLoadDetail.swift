import ChalkCore
import SwiftUI

/// The large map, what its shades mean, and the sets of every trained muscle. Goes in a `List` row or a
/// `ScrollView`.
struct MuscleLoadDetail: View {
    let summary: MuscleLoadSummary
    /// Also shows how many of the sets are done.
    let showsProgress: Bool

    var body: some View {
        VStack(spacing: 16) {
            if summary.loads.isEmpty {
                Text("No muscles to show yet")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 24)
            } else {
                map
                MuscleLoadLegend()
                rows
                note("Each set counts fully for the main muscles and half for the ones that help. Warm-ups don't count.")
            }
            if summary.skippedExercises == 1 {
                note("1 exercise lists no muscles.")
            } else if summary.skippedExercises > 1 {
                note("\(summary.skippedExercises) exercises list no muscles.")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var map: some View {
        VStack(spacing: 6) {
            MuscleMapView(summary: summary)
            HStack(spacing: 0) {
                Text("Front").frame(maxWidth: .infinity)
                Text("Back").frame(maxWidth: .infinity)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        // Makes the bodies 280 points tall where there is room.
        .frame(maxWidth: 280 * BodyShapes.size.width / BodyShapes.size.height)
        // The rows below say the same in numbers.
        .accessibilityHidden(true)
    }

    private var rows: some View {
        let most = summary.loads.first?.planned ?? 1
        return MuscleRows {
            ForEach(summary.loads) { load in
                MuscleRow(load: load, most: most, showsProgress: showsProgress)
            }
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct MuscleRows<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) { content }
            .font(.subheadline)
    }
}

private struct MuscleRow: View {
    let load: MuscleLoad
    let most: Double
    let showsProgress: Bool

    @Environment(\.dynamicTypeSize) private var typeSize

    private var count: String {
        showsProgress ? SetCount.progress(done: load.done, planned: load.planned) : SetCount.sets(load.planned)
    }

    var body: some View {
        let bar = MuscleBar(
            planned: load.planned / most, done: showsProgress ? load.done / most : load.planned / most)
        // Large text leaves no room for three columns: the numbers and the bar go under the name.
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                Text(load.muscle.name)
                Text(count).foregroundStyle(.secondary).monospacedDigit()
                bar
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        } else {
            // The name speaks for its whole row, so VoiceOver stops once per muscle.
            GridRow {
                Text(load.muscle.name).accessibilityValue(count)
                bar
                Text(count)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .gridColumnAlignment(.trailing)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Paler up to the planned sets, full up to the done ones. Both are shares of the longest bar.
private struct MuscleBar: View {
    let planned: Double
    let done: Double

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                shape.fill(.tint)
                    .opacity(contrast == .increased ? 0.45 : 0.3)
                    .frame(width: proxy.size.width * planned)
                shape.fill(.tint).frame(width: proxy.size.width * done)
            }
            .animation(reduceMotion ? nil : Motion.row, value: [planned, done])
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }

    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4)
    }
}

#if DEBUG
#Preview("In a list, progress") {
    List {
        MuscleLoadDetail(summary: .preview(done: 11, skipped: true), showsProgress: true)
    }
}

#Preview("In a scroll view, dark") {
    ScrollView {
        MuscleLoadDetail(summary: .preview(), showsProgress: false).padding()
    }
    .preferredColorScheme(.dark)
}

#Preview("Largest text") {
    ScrollView {
        MuscleLoadDetail(summary: .preview(done: 4), showsProgress: true).padding()
    }
    .dynamicTypeSize(.accessibility5)
}

#Preview("Empty") {
    List {
        MuscleLoadDetail(summary: .empty, showsProgress: false)
    }
}
#endif
