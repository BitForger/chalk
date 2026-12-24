import ChalkCore
import SwiftUI
import WidgetKit

struct CircularWeekView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: "dumbbell.fill")
                    .font(.caption)
                    .widgetAccentable()
                Text(snapshot.workoutsThisWeek, format: .number)
                    .font(.system(.title2, design: .rounded, weight: .bold))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Workouts this week")
        .accessibilityValue(snapshot.workoutsThisWeek.formatted())
    }
}

struct RectangularWeekView: View {
    let snapshot: WidgetSnapshot
    let today: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label("\(snapshot.workoutsThisWeek) this week", systemImage: "dumbbell.fill")
                .font(.headline)
                .widgetAccentable()
            WeekDots(days: snapshot.days, today: today)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
