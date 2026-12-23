import SwiftUI
import WidgetKit

@main
struct ChalkWidgetBundle: WidgetBundle {
    var body: some Widget {
        StartWorkoutWidget()
    }
}

struct StartWorkoutWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StartWorkout", provider: StaticProvider()) { _ in
            Label("Start Workout", systemImage: "dumbbell")
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "chalk://workout"))
        }
        .configurationDisplayName("Start Workout")
        .description("Open Chalk ready to train.")
        .supportedFamilies([.systemSmall])
    }
}

struct StaticEntry: TimelineEntry {
    let date: Date
}

struct StaticProvider: TimelineProvider {
    func placeholder(in context: Context) -> StaticEntry { StaticEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (StaticEntry) -> Void) { completion(StaticEntry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<StaticEntry>) -> Void) {
        completion(Timeline(entries: [StaticEntry(date: .now)], policy: .never))
    }
}
