import Foundation
import Testing
@testable import ChalkCore

private func calendar(_ zone: String, firstWeekday: Int = 2) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    calendar.firstWeekday = firstWeekday
    return calendar
}

private func date(
    _ calendar: Calendar, _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0
) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

private func workout(_ date: Date, sets: [LoggedSet] = [], exercise: String = "squat") -> LoggedWorkout {
    LoggedWorkout(
        startedAt: date, duration: 1800, exercises: [LoggedExercise(exerciseID: exercise, name: exercise, sets: sets)])
}

private let fiveAt100 = LoggedSet(weightKilograms: 100, reps: 5)

@Suite struct WeekTests {
    @Test func totalsAndEmptyWeeks() {
        let utc = calendar("UTC")
        let workouts = [
            workout(date(utc, 2026, 3, 2), sets: [fiveAt100, fiveAt100]),
            workout(date(utc, 2026, 3, 8, 23, 59), sets: [fiveAt100]),
            workout(date(utc, 2026, 3, 16, 0), sets: [fiveAt100]),
            workout(date(utc, 2025, 3, 16)),
        ]
        let weeks = WeekStatistics.weeks(
            from: date(utc, 2026, 3, 4), through: date(utc, 2026, 3, 17), workouts: workouts, calendar: utc)
        #expect(weeks.map(\.workouts) == [2, 0, 1])
        #expect(weeks.map(\.sets) == [3, 0, 1])
        #expect(weeks.map(\.volumeKilograms) == [1500, 0, 500])
        #expect(weeks.map(\.trainingSeconds) == [3600, 0, 1800])
    }

    @Test func respectsFirstWeekday() {
        let monday = calendar("UTC", firstWeekday: 2)
        let sunday = calendar("UTC", firstWeekday: 1)
        let onSunday = [workout(date(monday, 2026, 3, 8))]
        let now = date(monday, 2026, 3, 9)
        #expect(WeekStatistics.recent(2, workouts: onSunday, now: now, calendar: monday).map(\.workouts) == [1, 0])
        #expect(WeekStatistics.recent(2, workouts: onSunday, now: now, calendar: sunday).map(\.workouts) == [0, 1])
    }

    @Test func respectsTimeZone() {
        let utc = calendar("UTC")
        let auckland = calendar("Pacific/Auckland")
        // Sunday evening in UTC is already Monday in Auckland.
        let workouts = [workout(date(utc, 2026, 6, 7, 20))]
        let now = date(utc, 2026, 6, 10)
        #expect(WeekStatistics.recent(2, workouts: workouts, now: now, calendar: utc).map(\.workouts) == [1, 0])
        #expect(WeekStatistics.recent(2, workouts: workouts, now: now, calendar: auckland).map(\.workouts) == [0, 1])
    }

    /// São Paulo's clocks used to jump forward at midnight on a Sunday, so that week starts at 01:00.
    @Test(arguments: [
        ("Europe/Berlin", 2, 2026, 3), ("America/New_York", 1, 2026, 11), ("America/Sao_Paulo", 1, 2018, 11),
        ("America/Sao_Paulo", 1, 2018, 2),
    ])
    func clockChangesKeepWeeksWhole(zone: String, firstWeekday: Int, year: Int, month: Int) {
        let local = calendar(zone, firstWeekday: firstWeekday)
        let start = date(local, year, month, 1)
        let days = (0..<56).map { local.date(byAdding: .day, value: $0, to: start)! }
        let weeks = WeekStatistics.weeks(
            from: days[0], through: days[55], workouts: days.map { workout($0) }, calendar: local)
        #expect(weeks.map(\.workouts).reduce(0, +) == 56)
        #expect(weeks.dropFirst().dropLast().allSatisfy { $0.workouts == 7 })
        #expect(WeeklyStreak(dates: days, now: days[55], calendar: local).current == weeks.count)
        #expect(WeeklyStreak(dates: days, now: days[55], calendar: local).longest == weeks.count)
    }

    @Test func crossesTheYearBoundary() {
        let utc = calendar("UTC")
        let dates = [date(utc, 2026, 12, 23), date(utc, 2026, 12, 31), date(utc, 2027, 1, 5)]
        let weeks = WeekStatistics.recent(3, workouts: dates.map { workout($0) }, now: dates[2], calendar: utc)
        #expect(weeks.map(\.workouts) == [1, 1, 1])
        #expect(WeeklyStreak(dates: dates, now: dates[2], calendar: utc).current == 3)
    }
}

@Suite struct StreakTests {
    let utc = calendar("UTC")

    private func streak(weeksAgo: [Int]) -> WeeklyStreak {
        let now = date(utc, 2026, 6, 10)
        return WeeklyStreak(
            dates: weeksAgo.map { utc.date(byAdding: .weekOfYear, value: -$0, to: now)! }, now: now, calendar: utc)
    }

    @Test(arguments: [
        ([], 0, 0), ([0], 1, 1), ([1], 1, 1), ([2], 0, 1), ([1, 2, 3], 3, 3), ([0, 0, 1, 3, 4, 5], 2, 3),
        ([0, 2, 3], 1, 2),
    ] as [([Int], Int, Int)])
    func counts(weeksAgo: [Int], current: Int, longest: Int) {
        let streak = streak(weeksAgo: weeksAgo)
        #expect(streak.current == current)
        #expect(streak.longest == longest)
    }
}

@Suite struct MuscleSetTests {
    @Test func countsPrimaryMusclesMostFirst() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let workouts = [
            workout(now, sets: [fiveAt100, fiveAt100], exercise: "row"),
            workout(now, sets: [fiveAt100], exercise: "curl"),
            workout(now, sets: [fiveAt100], exercise: "deleted"),
        ]
        let result = MuscleSets.count(
            in: workouts, primaryMuscles: ["row": [.lats, .middleBack], "curl": [.biceps, .lats]])
        #expect(result.map(\.muscle) == [.lats, .middleBack, .biceps])
        #expect(result.map(\.sets) == [3, 2, 1])
    }

    @Test func overviewUsesTheLast28Days() {
        let utc = calendar("UTC")
        let now = date(utc, 2026, 6, 28)
        let overview = TrainingOverview(
            workouts: [
                workout(date(utc, 2026, 5, 31, 23), sets: [fiveAt100]),
                workout(date(utc, 2026, 6, 1, 0), sets: [fiveAt100]),
            ],
            primaryMuscles: ["squat": [.quadriceps]], now: now, calendar: utc)
        #expect(overview.muscles == [MuscleSets(muscle: .quadriceps, sets: 1)])
        #expect(overview.days.count == 2)
        #expect(overview.weeks.count == 12)
    }
}

@Suite struct ExerciseHistoryTests {
    let utc = calendar("UTC")

    @Test func sessionValuesAndRecords() throws {
        let first = date(utc, 2026, 1, 1), second = date(utc, 2026, 2, 1), third = date(utc, 2026, 3, 1)
        let history = ExerciseHistory(exerciseID: "squat", workouts: [
            workout(third, sets: [LoggedSet(weightKilograms: 100, reps: 5)]),
            workout(first, sets: [LoggedSet(weightKilograms: 100, reps: 5), LoggedSet(weightKilograms: 60, reps: 20)]),
            workout(second, sets: [LoggedSet(weightKilograms: 110, reps: 1)]),
        ])
        #expect(history.sessions.map(\.date) == [first, second, third])
        #expect(history.sessions[0].values == [
            .heaviestWeight: 100, .estimatedOneRepMax: 100 * (1 + 5.0 / 30), .volume: 1700, .reps: 20,
        ])
        #expect(history.records[.heaviestWeight]?.value == 110)
        #expect(history.records[.heaviestWeight]?.date == second)
        // Equalling a record later does not move its date.
        #expect(history.records[.estimatedOneRepMax]?.date == first)
        #expect(history.records[.mostReps]?.value == 20)
        #expect(history.records[.longestDuration] == nil)
    }

    @Test func sameExerciseTwiceIsOneSession() {
        var double = workout(date(utc, 2026, 1, 1), sets: [fiveAt100])
        double.exercises += double.exercises
        let history = ExerciseHistory(exerciseID: "squat", workouts: [double])
        #expect(history.sessions.count == 1)
        #expect(history.sessions[0].values[.volume] == 1000)
        #expect(ExerciseHistory.all(in: [double])["squat"] == history)
    }

    @Test func metricsFollowTrackingAndData() {
        let day = date(utc, 2026, 1, 1)
        let reps = ExerciseHistory(exerciseID: "squat", workouts: [workout(day, sets: [LoggedSet(reps: 12)])])
        #expect(reps.metrics(for: .bodyweightReps) == [.reps])
        #expect(reps.metrics(for: .duration) == [.reps])
        #expect(reps.metrics(for: nil) == [.reps])
        let run = ExerciseHistory(
            exerciseID: "squat",
            workouts: [workout(day, sets: [LoggedSet(durationSeconds: 1500, distanceMeters: 5000)])])
        #expect(run.metrics(for: .distanceAndDuration) == [.distance, .duration])
        #expect(run.records(for: .distanceAndDuration).map(\.kind) == [.longestDistance, .longestDuration])
        #expect(ExerciseHistory(exerciseID: "squat", workouts: []).metrics(for: .weightAndReps).isEmpty)
    }

    @Test func rangesFilterAndSuggest() {
        let now = date(utc, 2026, 12, 1)
        let dates = [date(utc, 2024, 1, 1), date(utc, 2026, 1, 1), date(utc, 2026, 7, 1), date(utc, 2026, 9, 1, 0)]
        let history = ExerciseHistory(exerciseID: "squat", workouts: dates.map { workout($0, sets: [fiveAt100]) })
        let counts = ProgressRange.allCases.map {
            history.points(for: .heaviestWeight, range: $0, now: now, calendar: utc).count
        }
        #expect(counts == [1, 2, 3, 4])
        #expect(history.suggestedRange(for: .heaviestWeight, now: now, calendar: utc) == .sixMonths)
    }
}

@Suite struct MonthGridTests {
    @Test func laysOutDaysFromTheFirstWeekday() {
        // 1 March 2026 is a Sunday.
        let monday = calendar("UTC", firstWeekday: 2)
        let sunday = calendar("UTC", firstWeekday: 1)
        #expect(MonthGrid(containing: date(monday, 2026, 3, 20), calendar: monday).leadingBlanks == 6)
        #expect(MonthGrid(containing: date(sunday, 2026, 3, 20), calendar: sunday).leadingBlanks == 0)
        #expect(MonthGrid(containing: date(monday, 2026, 3, 20), calendar: monday).days.count == 31)
    }

    @Test func daysMatchStartOfDayWhenMidnightIsSkipped() {
        let local = calendar("America/Sao_Paulo", firstWeekday: 1)
        let grid = MonthGrid(containing: date(local, 2018, 11, 20), calendar: local)
        #expect(grid.days == (1...30).map { local.startOfDay(for: date(local, 2018, 11, $0)) })
    }

    @Test func monthsEndAtTheChosenOne() {
        let utc = calendar("UTC")
        let months = MonthGrid.months(3, endingMonthsAgo: 1, before: date(utc, 2026, 3, 31), calendar: utc)
        #expect(months.map(\.start) == [2025, 2026, 2026].enumerated().map { date(utc, $1, [12, 1, 2][$0], 1, 0) })
    }
}
