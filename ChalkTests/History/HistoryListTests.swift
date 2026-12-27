import ChalkCore
import Foundation
import SwiftData
import Testing
@testable import Chalk

@MainActor @Suite struct HistoryListTests {
    let store: HistoryTestStore

    init() throws { store = try HistoryTestStore() }

    private func load() async throws -> [WorkoutSummary] {
        try await WorkoutSummary.loadAll(from: store.container, exercises: store.library.all)
    }

    @Test func listsOnlyFinishedWorkoutsNewestFirst() async throws {
        try store.log("Old", exercises: [(HistoryTestStore.squat, [store.lift(100, 5), store.lift(20, 10, .warmUp)])])
        try store.log("New", day: 2, exercises: [])
        try store.log("Active", day: 3, exercises: [], finished: false)
        let loaded = try await load()
        #expect(loaded.map(\.title) == ["New", "Old"])
        #expect(loaded[1].volumeKilograms == 500)
        #expect(loaded[1].duration == 3600)
        #expect(loaded[1].exerciseNames == ["Barbell Squat"])
    }

    private func calendar() throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        calendar.firstWeekday = 2
        return calendar
    }

    @Test func groupsByWeekWithoutMixingBoundaries() throws {
        let calendar = try calendar()
        let monday = try #require(calendar.date(from: DateComponents(year: 2026, month: 2, day: 2)))
        let dates = [monday.addingTimeInterval(86_400), monday, monday.addingTimeInterval(-1)]
        let id = try store.log(exercises: []).persistentModelID
        let workouts = dates.map {
            WorkoutSummary(
                id: id, title: "", startedAt: $0, duration: 0, volumeKilograms: 0, exerciseNames: [], searchText: "")
        }
        let weeks = HistoryWeek.group(workouts, query: "", calendar: calendar)
        #expect(weeks.map(\.workouts.count) == [2, 1])
        #expect(weeks.first?.start == monday)
        #expect(weeks.last?.end == monday)
    }

    @Test func weeksAreNamedByHowLongAgoTheyWere() throws {
        let calendar = try calendar()
        func day(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: year, month: month, day: day)))
        }
        let now = try day(2026, 12, 24)
        func name(_ start: Date) throws -> String {
            let end = try #require(calendar.date(byAdding: .day, value: 7, to: start))
            return HistoryWeek(start: start, end: end, workouts: []).name(now: now, calendar: calendar)
        }
        #expect(try name(day(2026, 12, 21)) == "This Week")
        #expect(try name(day(2026, 12, 14)) == "Last Week")
        #expect(try !name(day(2026, 12, 7)).contains("2026"))
        #expect(try name(day(2025, 12, 1)).contains("2025"))
    }

    @Test func marksExercisesThatBrokeARecordOnTheDay() async throws {
        let squat = HistoryTestStore.squat
        try store.log("First", exercises: [(squat, [store.lift(100, 5)])])
        try store.log("Same", day: 2, exercises: [(squat, [store.lift(100, 5)])])
        try store.log("Better", day: 4, exercises: [(squat, [store.lift(20, 5, .warmUp), store.lift(105, 5)])])
        let loaded = try await load()
        #expect(loaded.map(\.title) == ["Better", "Same", "First"])
        // The very first time is nothing to beat.
        #expect(loaded.map { $0.exercises.map(\.isRecord) } == [[true], [false], [false]])
        #expect(loaded[0].setCount == 2)
        #expect(loaded[0].exercises[0].sets.count == 1)
    }

    @Test func anExerciseIsSummedUpInOneLine() async throws {
        try store.log(exercises: [
            (HistoryTestStore.squat, [store.lift(100, 5), store.lift(100, 4)]),
            (HistoryTestStore.bench, [store.lift(60, 8), store.lift(70, 5)]),
        ])
        let lines = try #require(try await load().first).exercises.map {
            $0.line(weightUnit: .kilograms, distanceUnit: .kilometers)
        }
        #expect(lines == ["100 × 5 4", "60–70 × 8 5"])
    }

    @Test(arguments: [
        ("push", 1), ("PUSH bench", 1), ("squat", 1), ("knee felt", 1), ("  ", 2), ("squat bench", 0),
    ])
    func searchesTitleNotesAndExercises(query: String, matches: Int) async throws {
        try store.log("Push Day", exercises: [(HistoryTestStore.bench, [store.lift(60, 5)])])
        let legs = try store.log("Legs", day: 1, exercises: [(HistoryTestStore.squat, [store.lift(100, 5)])])
        try store.session.edit(legs) { $0.notes = "Knee felt fine" }
        let weeks = HistoryWeek.group(try await load(), query: query)
        #expect(weeks.flatMap(\.workouts).count == matches)
    }

    @Test func unnamedWorkoutsGetAUsefulTitle() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let morning = try #require(calendar.date(from: DateComponents(year: 2026, month: 2, day: 1, hour: 8)))
        func title(_ name: String, _ muscles: [Muscle]) -> String {
            WorkoutTitle.text(title: name, startedAt: morning, primaryMuscles: muscles, calendar: calendar)
        }
        #expect(title(" Legs ", [.chest]) == "Legs")
        #expect(title("", []) == "Morning Workout")
        #expect(title(" ", [.biceps, .chest, .chest]).hasPrefix(Muscle.chest.name))
    }

    @Test func modelReloadsOnlyAfterASave() async throws {
        let model = HistoryModel()
        try store.log("A", exercises: [])
        await model.refresh(from: store.container, exercises: [])
        #expect(model.workouts?.count == 1)
        try store.log("B", day: 1, exercises: [])
        await model.refresh(from: store.container, exercises: [])
        #expect(model.workouts?.count == 1)
        model.storeDidSave()
        await model.refresh(from: store.container, exercises: [])
        #expect(model.workouts?.count == 2)
    }

    @Test func savingPostsTheNotificationTheListWaitsFor() async throws {
        try await confirmation { confirm in
            let token = NotificationCenter.default.addObserver(
                forName: ModelContext.didSave, object: store.container.mainContext, queue: nil) { _ in confirm() }
            defer { NotificationCenter.default.removeObserver(token) }
            try store.log("A", exercises: [])
        }
    }

    /// Loading may take a moment, but it must leave the main thread free, and searching must fit in a keystroke.
    @Test func staysResponsiveWithTwelveHundredWorkouts() async throws {
        let ids = store.library.all.prefix(5).map(\.id)
        for day in 0..<1200 {
            let start = HistoryTestStore.day0.addingTimeInterval(Double(day) * 86_400)
            let workout = Workout(title: "Workout \(day)", startedAt: start, endedAt: start.addingTimeInterval(3600))
            store.container.mainContext.insert(workout)
            for (index, id) in ids.enumerated() {
                let exercise = WorkoutExercise(exerciseID: id, exerciseName: id, sortIndex: index)
                exercise.workout = workout
                for set in 0..<4 {
                    WorkoutSet(sortIndex: set, weightKilograms: 50, reps: 5, completedAt: start).exercise = exercise
                }
            }
        }
        try store.container.mainContext.save()

        let clock = ContinuousClock()
        var loaded: [WorkoutSummary] = []
        var keptMainThreadFree = false
        // Other tests share the main thread and can hold it up. A load that runs there itself would fail every attempt.
        for _ in 0..<5 where !keptMainThreadFree {
            let ticker = Task { @MainActor in
                var longest = Duration.zero
                while !Task.isCancelled {
                    let start = clock.now
                    try? await Task.sleep(for: .milliseconds(5))
                    longest = max(longest, start.duration(to: clock.now))
                }
                return longest
            }
            let start = clock.now
            loaded = try await load()
            let loadTime = start.duration(to: clock.now)
            ticker.cancel()
            keptMainThreadFree = await ticker.value < loadTime / 2
        }
        #expect(loaded.count == 1200)
        #expect(loaded[0].volumeKilograms == 5000)
        #expect(keptMainThreadFree)

        let searchTime = clock.measure { _ = HistoryWeek.group(loaded, query: "workout 119") }
        #expect(searchTime < .milliseconds(250))
    }
}
