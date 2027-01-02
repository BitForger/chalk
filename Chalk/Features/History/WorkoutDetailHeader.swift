import ChalkCore
import SwiftUI

/// Cover, name, date, totals and notes at the top of the detail screen.
struct WorkoutDetailHeader: View {
    let detail: WorkoutDetail
    let recordCount: Int

    @Environment(AppSettings.self) private var settings
    @Environment(\.workoutCovers) private var covers
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                if !typeSize.isAccessibilitySize {
                    CoverView(cover: covers.cover(routineID: detail.routineID, exerciseIDs: detail.exerciseIDs), size: 72)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(detail.title).font(.title2.bold()).foregroundStyle(Color(.label))
                    Text(detail.startedAt, format: .dateTime.weekday(.wide).day().month(.wide).year())
                    if detail.duration.isKnownLength {
                        Text(detail.startedAt..<max(detail.startedAt, detail.endedAt), format: timeFormat)
                    } else {
                        Text(detail.startedAt, format: .dateTime.hour().minute())
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
            }
            // One row if it fits, otherwise a list, for example with large text.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) { stats }
                EqualColumns(count: typeSize.isAccessibilitySize ? 1 : 2, spacing: 12) { stats }
            }
            if !detail.notes.isEmpty {
                Text(detail.notes).textSelection(.enabled)
            }
        }
    }

    @ViewBuilder private var stats: some View {
        if detail.duration.isKnownLength { WorkoutStat("time", detail.duration.workoutLength) }
        WorkoutStat(detail.completedSetCount == 1 ? "set" : "sets", detail.completedSetCount.formatted())
        if detail.volumeKilograms > 0 {
            WorkoutStat(
                "\(settings.weightUnit.symbol) lifted",
                settings.weightUnit.value(fromKilograms: detail.volumeKilograms)
                    .formatted(.number.precision(.fractionLength(0))))
        }
        if recordCount > 0 { WorkoutStat(recordCount == 1 ? "record" : "records", recordCount.formatted()) }
    }

    /// Shows the day as well when the workout ran past midnight.
    private var timeFormat: Date.IntervalFormatStyle {
        let isOneDay = Calendar.current.isDate(detail.startedAt, inSameDayAs: detail.endedAt)
        return isOneDay ? .interval.hour().minute() : .interval.day().month().hour().minute()
    }
}

private struct WorkoutStat: View {
    let name: LocalizedStringKey
    let value: String

    init(_ name: LocalizedStringKey, _ value: String) {
        self.name = name
        self.value = value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.title3.bold()).monospacedDigit()
            Text(name).font(.subheadline).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
