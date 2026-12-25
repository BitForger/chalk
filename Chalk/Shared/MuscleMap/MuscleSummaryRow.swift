import ChalkCore
import SwiftUI

/// The compact content of a muscle card: a small map beside the muscles trained most. The caller makes it
/// a button.
struct MuscleSummaryRow: View {
    let summary: MuscleLoadSummary
    /// Has VoiceOver say how many of each muscle's sets are done.
    let showsProgress: Bool
    var lastLine: Text?

    @Environment(\.dynamicTypeSize) private var typeSize

    private var top: ArraySlice<MuscleLoad> { summary.loads.prefix(4) }

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 14))
        layout {
            MuscleMapView(summary: summary)
                .frame(height: 84)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Muscles").font(.headline)
                Group {
                    if summary.loads.isEmpty {
                        Text("No muscles to show yet")
                    } else {
                        Text(top.map(\.muscle).muscleNames)
                            .accessibilityLabel(spoken)
                    }
                    lastLine
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var spoken: String {
        top.map { load in
            let count = showsProgress
                ? SetCount.progress(done: load.done, planned: load.planned) : SetCount.sets(load.planned)
            return "\(load.muscle.name), \(count)"
        }
        .formatted(.list(type: .and, width: .narrow))
    }
}

#if DEBUG
#Preview("In a list") {
    List {
        MuscleSummaryRow(summary: .preview(done: 4), showsProgress: true, lastLine: Text("4 of 25 sets"))
        MuscleSummaryRow(summary: .preview(), showsProgress: false)
        MuscleSummaryRow(summary: .empty, showsProgress: false)
    }
}

#Preview("Largest text, dark") {
    List {
        MuscleSummaryRow(summary: .preview(done: 4), showsProgress: true, lastLine: Text("4 of 25 sets"))
    }
    .dynamicTypeSize(.accessibility5)
    .preferredColorScheme(.dark)
}
#endif
