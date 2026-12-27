import ChalkCore
import Charts
import SwiftUI

/// The totals of a week, and a bar for each of the last ones. Drag across the bars to read another week.
struct WeeksCard: View {
    let overview: TrainingOverview

    @Environment(AppSettings.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selectedDate: Date?

    private var selected: WeekStatistics? {
        guard let selectedDate else { return overview.thisWeek }
        return overview.weeks.last { $0.start <= selectedDate } ?? overview.weeks.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let week = selected {
                HStack(alignment: .firstTextBaseline) {
                    Text(name(of: week)).font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if week.id != overview.thisWeek?.id {
                        Button("This Week") { selectedDate = nil }.font(.subheadline.weight(.semibold))
                    }
                }
                figures(week)
                Text(sentence(for: week))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            chart
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.quaternary, in: .rect(cornerRadius: 24))
        .sensoryFeedback(.selection, trigger: selected?.id)
    }

    private func figures(_ week: WeekStatistics) -> some View {
        let volume = Quantity(kind: .volume, weightUnit: settings.weightUnit).plotted(week.volumeKilograms)
        // Two by two when the numbers of one row would be cut off.
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 18) { figures(week, volume) }.fixedSize()
            EqualColumns(count: typeSize.isAccessibilitySize ? 1 : 2, spacing: 12) { figures(week, volume) }
        }
    }

    @ViewBuilder private func figures(_ week: WeekStatistics, _ volume: Double) -> some View {
        WeekFigure(name: week.workouts == 1 ? "workout" : "workouts", value: week.workouts.formatted())
        WeekFigure(name: "time", value: week.trainingSeconds.workoutLength)
        WeekFigure(name: week.sets == 1 ? "set" : "sets", value: week.sets.formatted())
        WeekFigure(
            name: "\(settings.weightUnit.symbol) lifted",
            value: volume.formatted(.number.precision(.fractionLength(0))))
    }

    /// Compares with the week before, and tells the streak.
    private func sentence(for week: WeekStatistics) -> String {
        var parts: [String] = []
        if let index = overview.weeks.firstIndex(where: { $0.id == week.id }), index > 0 {
            let difference = week.volumeKilograms - overview.weeks[index - 1].volumeKilograms
            let amount = Quantity(kind: .volume, weightUnit: settings.weightUnit).string(abs(difference))
            // Nothing yet this week is no reason to be told what is missing.
            if week.workouts > 0, abs(difference) >= 0.5 {
                parts.append(difference > 0
                    ? String(localized: "\(amount) more than the week before.")
                    : String(localized: "\(amount) less than the week before."))
            }
        }
        let streak = overview.streak
        if streak.current > 0 {
            parts.append(streak.longest > streak.current
                ? String(localized: "\(streak.current.inflected(.week)) in a row, your longest is \(streak.longest).")
                : String(localized: "\(streak.current.inflected(.week)) in a row, your longest yet."))
        } else {
            parts.append(String(localized: "Train this week to start a streak."))
        }
        return parts.joined(separator: " ")
    }

    private var chart: some View {
        let calendar = overview.calendar
        let highest = max(4, overview.weeks.map(\.workouts).max() ?? 4)
        return Chart(overview.weeks) { week in
            BarMark(
                x: .value("Week", week.start, unit: .weekOfYear, calendar: calendar),
                y: .value("Workouts", week.workouts), width: .ratio(0.7))
                .clipShape(.rect(cornerRadius: 5))
                .foregroundStyle(.tint)
                .opacity(week.id == selected?.id ? 1 : 0.4)
                .accessibilityLabel(name(of: week))
                .accessibilityValue(week.workouts.inflected(.workout))
        }
        .chartYScale(domain: 0...highest)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: monthStarts) {
                AxisValueLabel(format: .dateTime.month(.abbreviated))
            }
        }
        .chartXSelection(value: Binding(
            get: { selectedDate },
            // Keeps the choice when the finger lifts, like `ProgressChart`.
            set: { if let date = $0 { selectedDate = date } }
        ))
        .accessibilityLabel("Workouts per Week")
        // Larger axis labels would collide. The numbers above the chart grow with the text size.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(height: 96)
    }

    /// The months that begin in the chart. One that begins in the last week has no room for its name.
    private var monthStarts: [Date] {
        guard let first = overview.weeks.first?.start else { return [] }
        let months = Set(overview.weeks.compactMap { overview.calendar.dateInterval(of: .month, for: $0.start)?.start })
        return months.filter { $0 >= first }.sorted()
    }

    private func name(of week: WeekStatistics) -> String {
        if week.id == overview.thisWeek?.id { return String(localized: "This week") }
        // Six days on, not seven, so the week reads "Mar 2 – 8".
        let last = overview.calendar.date(byAdding: .day, value: 6, to: week.start) ?? week.start
        return (week.start..<last).formatted(.interval.day().month(.abbreviated))
    }
}

private struct WeekFigure: View {
    let name: LocalizedStringKey
    let value: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.title2.bold())
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : Motion.number, value: value)
            Text(name).font(.subheadline).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}
