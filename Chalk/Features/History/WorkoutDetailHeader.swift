import ChalkCore
import SwiftUI

/// Name, date, totals and notes at the top of the detail screen.
struct WorkoutDetailHeader: View {
    @Environment(AppSettings.self) private var settings
    let detail: WorkoutDetail
    let recordCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(detail.title)
                .font(.title2.bold())
            Text(detail.startedAt, format: .dateTime.weekday(.wide).day().month(.wide).year())
            Text(detail.startedAt..<max(detail.startedAt, detail.endedAt), format: timeFormat)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)

        // One row if it fits, otherwise a list, for example with large text.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top) { stats }
            VStack(alignment: .leading) { stats }
        }

        if !detail.notes.isEmpty {
            Text(detail.notes)
                .textSelection(.enabled)
        }
    }

    @ViewBuilder private var stats: some View {
        WorkoutStat("Duration", detail.duration.workoutLength)
        WorkoutStat("Volume", settings.weightUnit.volume(fromKilograms: detail.volumeKilograms))
        WorkoutStat("Sets", detail.completedSetCount.formatted())
        if recordCount > 0 { WorkoutStat("Records", recordCount.formatted()) }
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
        VStack(alignment: .leading) {
            Text(value)
                .font(.headline)
                .monospacedDigit()
            Text(name)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
