import ChalkCore
import SwiftUI
import WidgetKit

struct SmallWeekView: View {
    let snapshot: WidgetSnapshot
    let today: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WeekCount(count: snapshot.workoutsThisWeek)
            WeekDots(days: snapshot.days, today: today)
            Spacer(minLength: 0)
            // One line of detail fits. What to do next is more useful than what is done.
            if let routine = snapshot.nextRoutine {
                WidgetDetail(heading: "Up Next", title: routine.name)
            } else if let last = snapshot.lastWorkout {
                WidgetDetail(heading: "Last Workout", title: last.displayTitle)
            } else {
                Text("Start your first workout")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MediumWeekView: View {
    let snapshot: WidgetSnapshot
    let today: Date

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                WeekCount(count: snapshot.workoutsThisWeek)
                Spacer(minLength: 0)
                WeekDots(days: snapshot.days, today: today)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 8) {
                if snapshot.nextRoutine == nil, snapshot.lastWorkout == nil {
                    Text("Start your first workout")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxHeight: .infinity)
                }
                if let routine = snapshot.nextRoutine {
                    WidgetDetail(
                        heading: "Up Next", title: routine.name,
                        subtitle: routine.exerciseNames.formatted(.list(type: .and, width: .narrow)))
                }
                Spacer(minLength: 0)
                if let last = snapshot.lastWorkout {
                    Link(destination: AppLink.history) {
                        WidgetDetail(
                            heading: "Last Workout", title: last.displayTitle,
                            subtitle: last.startedAt.formatted(.dateTime.weekday().day().month()))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct WeekCount: View {
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(count, format: .number)
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .foregroundStyle(.chalk)
                .widgetAccentable()
            Text(count == 1 ? "workout this week" : "workouts this week")
                .font(.caption)
                .foregroundStyle(.secondary)
                .minimumScaleFactor(0.8)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// One mark per day of the week. Filled when trained, so it does not rely on color.
struct WeekDots: View {
    let days: [WidgetSnapshot.Day]
    let today: Date

    var body: some View {
        HStack(spacing: 2) {
            ForEach(days, id: \.date) { day in
                VStack(spacing: 3) {
                    Text(day.date, format: .dateTime.weekday(.narrow))
                        .font(.caption2.weight(isToday(day) ? .bold : .regular))
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(isToday(day) ? .primary : .secondary)
                    Image(systemName: day.isTrained ? "circle.fill" : "circle")
                        .font(.caption2)
                        .foregroundStyle(day.isTrained ? AnyShapeStyle(.chalk) : AnyShapeStyle(.tertiary))
                        .widgetAccentable(day.isTrained)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .lineLimit(1)
        .accessibilityElement()
        .accessibilityLabel("Days trained")
        .accessibilityValue(trainedDays)
    }

    private func isToday(_ day: WidgetSnapshot.Day) -> Bool { Calendar.current.isDate(day.date, inSameDayAs: today) }

    private var trainedDays: String {
        let names = days.filter(\.isTrained).map { $0.date.formatted(.dateTime.weekday(.wide)) }
        return names.isEmpty ? String(localized: "None yet") : names.formatted()
    }
}

struct WidgetDetail: View {
    let heading: LocalizedStringKey
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(heading)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(title)
                .font(.subheadline.bold())
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

extension WidgetSnapshot.LastWorkout {
    var displayTitle: String { title.isEmpty ? String(localized: "Workout") : title }
}
