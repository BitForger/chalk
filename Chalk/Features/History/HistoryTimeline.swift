import ChalkCore
import SwiftUI

/// Finished workouts along a line, newest first, by week.
struct HistoryTimeline: View {
    let model: HistoryModel
    @Binding var selection: WorkoutSummary.ID?
    let onDelete: (WorkoutSummary.ID) -> Void

    var body: some View {
        List(selection: $selection) {
            if model.query.isEmpty {
                WeekStrip(days: model.days) { selection = $0 }
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
                    .selectionDisabled()
            }
            ForEach(model.weeks) { week in
                Section {
                    ForEach(week.workouts) { workout in
                        TimelineRow(
                            workout: workout, isLast: workout.id == week.workouts.last?.id
                        ) { onDelete(workout.id) }
                    }
                } header: {
                    WeekHeader(week: week)
                }
                .listSectionSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .navigationLinkIndicatorVisibility(.hidden)
    }
}

/// The name of a week and what was done in it.
struct WeekHeader<Workout: TimelineWorkout>: View {
    let week: TimelineWeek<Workout>

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                name
                Spacer()
                totals
            }
            VStack(alignment: .leading) {
                name
                totals
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var name: some View { Text(week.name()).font(.headline).foregroundStyle(Color(.label)) }

    private var totals: some View {
        let count = week.workouts.count.inflected(.workout)
        return Text(week.duration.isKnownLength ? String(localized: "\(count), \(week.duration.workoutLength)") : count)
            .font(.subheadline)
            .foregroundStyle(Color(.secondaryLabel))
    }
}

/// The days of this week, with the trained ones filled in. A tap opens the workout of that day.
private struct WeekStrip: View {
    let days: [Date: [WorkoutSummary]]
    let onOpen: (WorkoutSummary.ID) -> Void

    var body: some View {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        let week = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start).map(calendar.startOfDay) }
        HStack(spacing: 0) {
            ForEach(week, id: \.self) { day in
                let workouts = days[day] ?? []
                VStack(spacing: 6) {
                    Text(day, format: .dateTime.weekday(.narrow)).font(.caption).foregroundStyle(.secondary)
                    Button { if let last = workouts.last { onOpen(last.id) } } label: {
                        Text(calendar.component(.day, from: day), format: .number)
                            // Written out, as a button's own font ignores the limit on the text size below.
                            .font(.body.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(workouts.isEmpty ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
                            .frame(width: 38, height: 38)
                            .background { if !workouts.isEmpty { Circle().fill(Brand.cobalt) } }
                            .overlay {
                                if calendar.isDateInToday(day) {
                                    Circle().strokeBorder(.tint, lineWidth: 2).padding(workouts.isEmpty ? 0 : -3)
                                }
                            }
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .disabled(workouts.isEmpty)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text(
                    "\(day.formatted(.dateTime.weekday(.wide).day().month(.wide))), \(workouts.count.inflected(.workout))"))
                .accessibilityHidden(workouts.isEmpty)
            }
        }
        // Seven columns leave no room for the largest text, like the system's own calendars.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}
