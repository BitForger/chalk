import ChalkCore
import SwiftUI
import WidgetKit

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Week", provider: WeekProvider()) { entry in
            WeekWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(AppLink.workout)
        }
        .configurationDisplayName("This Week")
        .description("Your workouts this week, your last workout and the routine that comes next.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct WeekWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WeekEntry

    var body: some View {
        if let snapshot = entry.snapshot {
            switch family {
            case .accessoryCircular: CircularWeekView(snapshot: snapshot)
            case .accessoryRectangular: RectangularWeekView(snapshot: snapshot, today: entry.date)
            case .accessoryInline: Label(
                snapshot.workoutsThisWeek == 1 ? "1 workout this week" : "\(snapshot.workoutsThisWeek) workouts this week",
                systemImage: "dumbbell")
            case .systemMedium: MediumWeekView(snapshot: snapshot, today: entry.date)
            default: SmallWeekView(snapshot: snapshot, today: entry.date)
            }
        } else if family == .accessoryCircular {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "dumbbell")
            }
            .accessibilityLabel("Open Chalk")
        } else {
            Label("Open Chalk to see your workouts", systemImage: "dumbbell")
                .font(.footnote)
        }
    }
}

#Preview(as: .systemMedium) {
    WeekWidget()
} timeline: {
    WeekEntry.example
    WeekEntry(date: .now, snapshot: nil)
}
