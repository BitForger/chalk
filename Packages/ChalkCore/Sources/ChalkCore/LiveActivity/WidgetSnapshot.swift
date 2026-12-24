import Foundation
import SwiftData

/// What the Home Screen and Lock Screen widgets show. Reading it never changes the store.
public struct WidgetSnapshot: Equatable, Sendable {
    public struct Day: Equatable, Sendable {
        public var date: Date
        public var isTrained: Bool

        public init(date: Date, isTrained: Bool) {
            self.date = date
            self.isTrained = isTrained
        }
    }

    public struct LastWorkout: Equatable, Sendable {
        /// Empty for an unnamed workout.
        public var title: String
        public var startedAt: Date
        public var duration: TimeInterval

        public init(title: String, startedAt: Date, duration: TimeInterval) {
            self.title = title
            self.startedAt = startedAt
            self.duration = duration
        }
    }

    public struct NextRoutine: Equatable, Sendable {
        public var name: String
        public var exerciseNames: [String]

        public init(name: String, exerciseNames: [String]) {
            self.name = name
            self.exerciseNames = exerciseNames
        }
    }

    /// The seven days of the current week, in the calendar's order.
    public var days: [Day]
    public var workoutsThisWeek: Int
    public var lastWorkout: LastWorkout?
    /// The routine after the one used last, in the user's order.
    public var nextRoutine: NextRoutine?

    public init(days: [Day], workoutsThisWeek: Int, lastWorkout: LastWorkout?, nextRoutine: NextRoutine?) {
        self.days = days
        self.workoutsThisWeek = workoutsThisWeek
        self.lastWorkout = lastWorkout
        self.nextRoutine = nextRoutine
    }

    /// Use a context of its own: this turns off autosave.
    public init(context: ModelContext, now: Date = .now, calendar: Calendar = .current) throws {
        context.autosaveEnabled = false
        let week = calendar.dateInterval(of: .weekOfYear, for: now) ?? DateInterval(start: now, duration: 0)
        let (start, end) = (week.start, week.end)
        let thisWeek = try context.fetch(FetchDescriptor<Workout>(
            predicate: #Predicate { $0.endedAt != nil && $0.startedAt >= start && $0.startedAt < end }))
        let trained = Set(thisWeek.map { calendar.startOfDay(for: $0.startedAt) })

        days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }.map {
            let day = calendar.startOfDay(for: $0)
            return Day(date: day, isTrained: trained.contains(day))
        }
        workoutsThisWeek = thisWeek.count

        var last = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.endedAt != nil }, sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        last.fetchLimit = 1
        lastWorkout = try context.fetch(last).first.map {
            LastWorkout(title: $0.title, startedAt: $0.startedAt, duration: $0.duration ?? 0)
        }

        let routines = try context.fetch(FetchDescriptor<Routine>(
            sortBy: [SortDescriptor(\.sortIndex), SortDescriptor(\.createdAt)]))
        nextRoutine = try Self.next(of: routines, context: context).map {
            NextRoutine(name: $0.name, exerciseNames: $0.orderedExercises.map(\.exerciseName))
        }
    }

    private static func next(of routines: [Routine], context: ModelContext) throws -> Routine? {
        let ids = routines.map { Optional($0.id) }
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.endedAt != nil && ids.contains($0.routineID) },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        guard let used = try context.fetch(descriptor).first?.routineID,
              let index = routines.firstIndex(where: { $0.id == used })
        else { return routines.first }
        return routines[(index + 1) % routines.count]
    }
}
