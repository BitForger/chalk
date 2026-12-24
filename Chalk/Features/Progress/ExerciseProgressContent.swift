import ChalkCore
import SwiftUI

/// The chart, records and recent sessions of an exercise that has been done at least once.
struct ExerciseProgressContent: View {
    let history: ExerciseHistory
    let tracking: TrackingStyle?

    @Environment(AppSettings.self) private var settings
    @State private var chosenMetric: ExerciseMetric?

    private static let recentCount = 5

    var body: some View {
        let metrics = history.metrics(for: tracking)
        VStack(alignment: .leading, spacing: 28) {
            if let first = metrics.first {
                let metric = chosenMetric.flatMap { metrics.contains($0) ? $0 : nil } ?? first
                ProgressChartSection(
                    history: history, metrics: metrics,
                    metric: Binding(get: { metric }, set: { chosenMetric = $0 }))
            }
            let records = history.records(for: tracking)
            if !records.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Records").font(.headline).accessibilityAddTraits(.isHeader)
                    ForEach(records) { record in
                        if record.id != records.first?.id { Divider() }
                        RecordRow(record: record, weightUnit: settings.weightUnit)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("Recent Sessions").font(.headline).accessibilityAddTraits(.isHeader)
                let recent = history.sessions.suffix(Self.recentCount).reversed()
                ForEach(recent) { session in
                    if session.id != recent.first?.id { Divider() }
                    SessionRow(session: session, weightUnit: settings.weightUnit)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct RecordRow: View {
    let record: DatedRecord
    let weightUnit: WeightUnit
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(record.kind.name)
                Text(record.date, format: .dateTime.day().month().year())
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                Text(Quantity(kind: record.kind.quantity, weightUnit: weightUnit).string(record.value))
                    .fontWeight(.semibold)
                if let detail {
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The set behind the number, when it says more than the number itself.
    private var detail: String? {
        guard (record.set.weightKilograms ?? 0) > 0, (record.set.reps ?? 0) > 0 else { return nil }
        return record.set.summary(weightUnit: weightUnit)
    }
}

private struct SessionRow: View {
    let session: ExerciseSession
    let weightUnit: WeightUnit

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(session.date, format: .dateTime.weekday().day().month().year())
            Text(session.sets.map { $0.summary(weightUnit: weightUnit) }.formatted(.list(type: .and, width: .narrow)))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
