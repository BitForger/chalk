import ChalkCore
import Charts
import SwiftUI

/// Workouts in each of the last weeks. Drag across the bars to read one.
struct WeeklyWorkoutsCard: View {
    let weeks: [WeekStatistics]
    let calendar: Calendar

    @State private var selectedDate: Date?

    private var selected: WeekStatistics? {
        guard let selectedDate else { return nil }
        return weeks.last { $0.start <= selectedDate } ?? weeks.first
    }

    var body: some View {
        let highlighted = selected ?? weeks.last
        let ticks = AxisTicks.enclosing(
            weeks.map { Double($0.workouts) } + [4], steps: AxisTicks.decimalSteps(from: 1), includingZero: true)
        HomeCard(title: "Workouts per Week") {
            if let highlighted {
                VStack(alignment: .leading, spacing: 2) {
                    Text(highlighted.workouts.inflected(.workout)).font(.title2.bold())
                    Text(name(of: highlighted)).font(.subheadline).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            Chart(weeks) { week in
                BarMark(
                    x: .value("Week", week.start, unit: .weekOfYear, calendar: calendar),
                    y: .value("Workouts", week.workouts), width: .ratio(0.6))
                    .clipShape(.rect(topLeadingRadius: 4, topTrailingRadius: 4))
                    .foregroundStyle(.tint)
                    .opacity(week.id == highlighted?.id ? 1 : 0.45)
                    .accessibilityLabel(name(of: week))
                    .accessibilityValue(week.workouts.inflected(.workout))
            }
            .chartYScale(domain: 0...(ticks.last ?? 4))
            .chartYAxis {
                AxisMarks(values: ticks) {
                    AxisGridLine()
                    AxisValueLabel(format: FloatingPointFormatStyle<Double>.number)
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .month, calendar: calendar)) {
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                }
            }
            .chartXSelection(value: Binding(
                get: { selectedDate },
                // Keeps the choice when the finger lifts, like `ProgressChart`.
                set: { if let date = $0 { selectedDate = date } }
            ))
            .accessibilityLabel("Workouts per Week")
            // Larger axis labels would collide. The value above the chart grows with the text size.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(height: 180)
        }
        .sensoryFeedback(.selection, trigger: selected?.id)
    }

    private func name(of week: WeekStatistics) -> String {
        if week.id == weeks.last?.id { return String(localized: "This week") }
        // Six days on, not seven, so the week reads "Mar 2 – 8".
        let last = calendar.date(byAdding: .day, value: 6, to: week.start) ?? week.start
        return (week.start..<last).formatted(.interval.day().month(.abbreviated))
    }
}
