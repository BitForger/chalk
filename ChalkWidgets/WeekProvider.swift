import ChalkCore
import OSLog
import SwiftData
import WidgetKit

struct WeekEntry: TimelineEntry {
    let date: Date
    /// `nil` when the store could not be read, for example before the first unlock after a restart.
    let snapshot: WidgetSnapshot?
}

struct WeekProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeekEntry { .example }

    func getSnapshot(in context: Context, completion: @escaping (WeekEntry) -> Void) {
        let entry = Self.read()
        // The widget gallery shows what a used widget looks like, not an empty one.
        completion(context.isPreview && entry.snapshot?.lastWorkout == nil ? .example : entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WeekEntry>) -> Void) {
        let entry = Self.read()
        let tomorrow = Calendar.current.nextDate(
            after: entry.date, matching: DateComponents(hour: 0), matchingPolicy: .nextTime)
        let retry = entry.date.addingTimeInterval(15 * 60)
        // The app reloads the widget when workouts change. By itself it only needs to notice a new day.
        completion(Timeline(entries: [entry], policy: .after(entry.snapshot == nil ? retry : tomorrow ?? retry)))
    }

    /// Opens the store afresh each time, so it always sees what the app saved last. Never saves.
    private static func read() -> WeekEntry {
        let now = Date.now
        do {
            let context = ModelContext(try ChalkStore.shared())
            return WeekEntry(date: now, snapshot: try WidgetSnapshot(context: context, now: now))
        } catch {
            Logger(subsystem: "dev.bitforger.chalk", category: "Widgets").error("Could not read workouts: \(error)")
            return WeekEntry(date: now, snapshot: nil)
        }
    }
}

extension WeekEntry {
    /// Shown in the widget gallery and while loading.
    static var example: WeekEntry {
        let now = Date.now
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        return WeekEntry(date: now, snapshot: WidgetSnapshot(
            days: days.enumerated().map { .init(date: $1, isTrained: [0, 2, 4].contains($0)) },
            workoutsThisWeek: 3,
            lastWorkout: .init(title: String(localized: "Upper Body"), startedAt: now.addingTimeInterval(-86_400), duration: 3_300),
            nextRoutine: .init(name: String(localized: "Lower Body"), exerciseNames: [
                String(localized: "Squat"), String(localized: "Deadlift"), String(localized: "Leg Press"),
            ])))
    }
}
