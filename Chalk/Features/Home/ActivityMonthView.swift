import ChalkCore
import SwiftUI

struct ActivityMonthView: View {
    let month: MonthGrid
    let overview: TrainingOverview

    var body: some View {
        let calendar = overview.calendar
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(month.start, format: .dateTime.month(.wide).year())
                    .font(.subheadline.weight(.semibold))
                Text(workoutCount.inflected(.workout))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            EqualColumns(count: 7) {
                ForEach(0..<7, id: \.self) { index in
                    Text(calendar.veryShortStandaloneWeekdaySymbols[(index + calendar.firstWeekday - 1) % 7])
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                }
                ForEach(0..<month.leadingBlanks, id: \.self) { index in
                    Color.clear.frame(height: 44).id("blank\(index)").accessibilityHidden(true)
                }
                ForEach(month.days, id: \.self) { day in
                    ActivityDayCell(
                        number: calendar.component(.day, from: day), day: day,
                        isToday: calendar.isDate(day, inSameDayAs: overview.now),
                        workouts: overview.days[day] ?? [])
                }
            }
            // Seven columns leave no room for the largest text, like the system's own calendars.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        .frame(maxWidth: .infinity)
    }

    private var workoutCount: Int {
        month.days.reduce(0) { $0 + (overview.days[$1]?.count ?? 0) }
    }
}

private struct ActivityDayCell: View {
    let number: Int
    let day: Date
    let isToday: Bool
    let workouts: [LoggedWorkout]

    var body: some View {
        if let workout = workouts.first {
            NavigationLink(value: workouts.count == 1 ? HomeRoute.workout(workout.id) : .day(day, workouts.map(\.id))) {
                label
                    .foregroundStyle(Color(.systemBackground))
                    .fontWeight(.semibold)
                    .background { Circle().fill(.tint).padding(3) }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(
                "\(day.formatted(.dateTime.weekday(.wide).day().month(.wide))), \(workouts.count.inflected(.workout))"))
        } else {
            label
                .foregroundStyle(isToday ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .fontWeight(isToday ? .bold : nil)
                .accessibilityHidden(true)
        }
    }

    private var label: some View {
        Text(number, format: .number)
            .font(.callout)
            .frame(maxWidth: .infinity, minHeight: 44)
    }
}
