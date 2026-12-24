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

    @Test func groupsByMonthWithoutMixingBoundaries() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let february = try #require(calendar.date(from: DateComponents(year: 2026, month: 2, day: 1)))
        let dates = [february.addingTimeInterval(86_400), february, february.addingTimeInterval(-1)]
        let id = try store.log(exercises: []).persistentModelID
        let workouts = dates.map {
            WorkoutSummary(
                id: id, title: "", startedAt: $0, duration: 0, volumeKilograms: 0, exerciseNames: [], searchText: "")
        }
        let months = HistoryMonth.group(workouts, query: "", calendar: calendar)
        #expect(months.map(\.workouts.count) == [2, 1])
        #expect(months.first?.start == february)
    }

    @Test(arguments: [
        ("push", 1), ("PUSH bench", 1), ("squat", 1), ("knee felt", 1), ("  ", 2), ("squat bench", 0),
    ])
    func searchesTitleNotesAndExercises(query: String, matches: Int) async throws {
        try store.log("Push Day", exercises: [(HistoryTestStore.bench, [store.lift(60, 5)])])
        let legs = try store.log("Legs", day: 1, exercises: [(HistoryTestStore.squat, [store.lift(100, 5)])])
        try store.session.edit(legs) { $0.notes = "Knee felt fine" }
        let months = HistoryMonth.group(try await load(), query: query)
        #expect(months.flatMap(\.workouts).count == matches)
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

        let searchTime = clock.measure { _ = HistoryMonth.group(loaded, query: "workout 119") }
        #expect(searchTime < .milliseconds(250))
    }
}
