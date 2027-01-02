import Foundation
import Testing
@testable import ChalkCore

/// Goes through a file each time, as the app does.
@Suite struct RoutineFinderTests {
    let store: TestStore

    init() throws { store = try TestStore() }

    /// A Fitbod file with one workout a day, or on the given days. Each exercise gets a warm-up and three sets of 8, 10 and 12 reps.
    private func fitbod(_ workouts: [[String]], days: [Int]? = nil) throws -> ImportedHistory {
        var rows = ["Date,Exercise,Reps,Weight(kg),Duration(s),Distance(m),Incline,Resistance,isWarmup,Note,multiplier"]
        for (index, exercises) in workouts.enumerated() {
            let day = Date(timeIntervalSince1970: 1_750_000_000 + Double(days?[index] ?? index) * 86_400)
            let date = day.formatted(.iso8601.dateSeparator(.dash).dateTimeSeparator(.space).timeSeparator(.colon)).dropLast()
            for exercise in exercises {
                if exercise == "Plank" {
                    rows += [40, 60, 65].map { "\(date) +0000,Plank,0,0,\($0),0,0,0,false,,0" }
                } else {
                    rows.append("\(date) +0000,\(exercise),15,20,0,0,0,0,true,,1")
                    rows += [8, 10, 12].map { "\(date) +0000,\(exercise),\($0),50,0,0,0,0,false,,1" }
                }
            }
        }
        return try history(rows.joined(separator: "\n"))
    }

    private func suggestions(_ workouts: [[String]], days: [Int]? = nil) async throws -> [SuggestedRoutine] {
        try await store.transfer.plan(fitbod(workouts, days: days)).suggestedRoutines
    }

    /// No two workouts are the same, as in a real export.
    private let pushPullLegs = [
        ["Barbell Bench Press", "Barbell Shoulder Press", "Dip", "Machine Fly"],
        ["Cable Row", "Lat Pulldown", "Barbell Curl", "Hammer Curls"],
        ["Back Squat", "Leg Extension", "Plank", "Romanian Deadlift"],
        ["Barbell Bench Press", "Barbell Shoulder Press", "Dip", "Cable Lateral Raise"],
        ["Cable Row", "Lat Pulldown", "Barbell Curl", "Pull Up"],
        ["Back Squat", "Leg Extension", "Plank", "Calf Press"],
        ["Barbell Bench Press", "Dip", "Cable Lateral Raise", "Machine Fly"],
        ["Cable Row", "Lat Pulldown", "Hammer Curls", "Pull Up"],
        ["Back Squat", "Leg Extension", "Plank", "Leg Press"],
        ["Barbell Bench Press", "Barbell Shoulder Press", "Dip", "Skullcrusher"],
    ]

    @Test func findsTheDaysOfASplit() async throws {
        let found = try await suggestions(pushPullLegs)
        #expect(Set(found.map(\.routine.name)) == ["Push", "Pull", "Legs"])
        #expect(found.first?.routine.name == "Push" && found.first?.workoutCount == 4)
        let push = try #require(found.first).routine
        // What was done most, in the order it was done. The skullcrusher of one day is left out.
        #expect(push.entries.prefix(3).map(\.exerciseKey) == ["Barbell Bench Press", "Barbell Shoulder Press", "Dip"])
        #expect(!push.entries.map(\.exerciseKey).contains("Skullcrusher"))
        let bench = push.entries[0].sets
        #expect(bench.count == 3)
        #expect(bench.allSatisfy { $0.kind == .working && $0.targetRepsLower == 8 && $0.targetRepsUpper == 12 })
        #expect(bench.allSatisfy { $0.weightKilograms == nil })
    }

    @Test func chosenOnesAreStoredWithTheWorkouts() async throws {
        var file = try fitbod(pushPullLegs)
        let found = try await store.transfer.plan(file).suggestedRoutines
        file.routines = found.map(\.routine).filter { $0.name == "Legs" }
        let result = try await store.transfer.add(file)
        #expect(result.addedWorkouts == 10 && result.addedRoutines == 1)
        let routine = try #require(try await store.transfer.backup().routines.first)
        #expect(routine.name == "Legs")
        #expect(routine.exercises.map(\.exerciseID).prefix(3) == ["Barbell_Squat", "Leg_Extensions", "Plank"])
        let plank = try #require(routine.exercises.first { $0.exerciseID == "Plank" })
        #expect(plank.sets.map(\.durationSeconds) == [60, 60, 60])
    }

    @Test func workoutsWithoutAPatternGiveNone() async throws {
        let names = ExerciseCatalog.bundled.exercises.filter { $0.tracking == .weightAndReps }.map(\.name)
            .filter { !$0.contains(",") }
        // Every exercise only once.
        #expect(try await suggestions((0..<12).map { Array(names[($0 * 5)..<($0 * 5 + 5)]) }).isEmpty)
        // Three alike among many that are not.
        let few = (0..<9).map { Array(names[($0 * 5)..<($0 * 5 + 5)]) } + Array(repeating: pushPullLegs[0], count: 3)
        #expect(try await suggestions(few).isEmpty)
        // With more of them it is a pattern.
        let many = (0..<5).map { Array(names[($0 * 5)..<($0 * 5 + 5)]) } + Array(repeating: pushPullLegs[0], count: 5)
        #expect(try await suggestions(many).map(\.routine.name) == ["Push"])
    }

    @Test func oneWorkoutIsNotAPattern() async throws {
        #expect(try await suggestions([pushPullLegs[0]]).isEmpty)
        #expect(try await suggestions(Array(repeating: pushPullLegs[0], count: 2)).count == 1)
    }

    @Test func aNewProgramReplacesTheOldOne() async throws {
        // Three times a week for ten weeks, and something else in the last two.
        let days = (0..<30).map { $0 / 3 * 7 + $0 % 3 * 2 }
        let old = (0..<24).map { pushPullLegs[$0 % 3] }
        let new = [["Deadlift", "Push Up", "Dumbbell Row"], ["Front Squat", "Landmine Press", "Chin Up"]]
        let found = try await suggestions(old + (0..<6).map { new[$0 % 2] }, days: days)
        #expect(Set(found.map { Set($0.routine.entries.map(\.exerciseKey)) }) == Set(new.map { Set($0) }))
        #expect(found.map(\.workoutCount) == [3, 3])
    }

    @Test func aChangedDayHasWhatIsDoneNow() async throws {
        let days = (0..<20).map { $0 * 3 }
        let old = ["Barbell Bench Press", "Dip", "Machine Fly", "Skullcrusher"]
        let new = ["Barbell Bench Press", "Dip", "Cable Lateral Raise", "Push Up"]
        let found = try await suggestions(Array(repeating: old, count: 15) + Array(repeating: new, count: 5), days: days)
        #expect(found.map { $0.routine.entries.map(\.exerciseKey) } == [new])
        // Three of them are from before the change.
        #expect(found.first?.workoutCount == 8)
    }

    @Test func aDayDoneOnceLatelyIsTakenAsItWas() async throws {
        // Legs are known from earlier. The last time is the only one among the recent workouts.
        let legs = ["Back Squat", "Leg Extension", "Calf Press"]
        let workouts = Array(repeating: pushPullLegs[2], count: 4) + Array(repeating: pushPullLegs[0], count: 5) + [legs]
        let found = try await suggestions(workouts, days: [0, 4, 8, 12, 40, 44, 48, 52, 56, 58])
        #expect(found.map(\.routine.name) == ["Push", "Legs"])
        #expect(found.last?.routine.entries.map(\.exerciseKey) == legs && found.last?.workoutCount == 1)
    }

    @Test func aBreakBeforeTheLastWorkoutHidesNothing() async throws {
        let found = try await suggestions(pushPullLegs, days: Array(0..<9) + [200])
        #expect(Set(found.map(\.routine.name)) == ["Push", "Pull", "Legs"])
    }

    @Test func aMixedDayIsFullBody() async throws {
        let day = ["Back Squat", "Barbell Bench Press", "Cable Row"]
        #expect(try await suggestions(Array(repeating: day, count: 4)).map(\.routine.name) == ["Full Body"])
    }

    @Test func twoDaysOfOneKindAreToldApart() async throws {
        let days = [["Barbell Bench Press", "Machine Fly", "Dip"], ["Barbell Shoulder Press", "Cable Lateral Raise", "Push Up"]]
        #expect(try await suggestions((0..<8).map { days[$0 % 2] }).map(\.routine.name) == ["Push A", "Push B"])
    }

    @Test func theNameInTheOtherAppWins() async throws {
        let rows = (1...4).flatMap { day in
            ["Squat (Barbell)", "Leg Press (Machine)"].map { "2024-05-0\(day) 10:00:00,Monster Day,\($0),1,100,5" }
        }
        let file = try history((["Date,Workout Name,Exercise Name,Set Order,Weight,Reps"] + rows).joined(separator: "\n"))
        #expect(try await store.transfer.plan(file).suggestedRoutines.map(\.routine.name) == ["Monster Day"])
    }

    @Test func aLaterExportSuggestsNothingAgain() async throws {
        _ = try await store.transfer.add(fitbod(pushPullLegs))
        let later = try await store.transfer.plan(fitbod(pushPullLegs + pushPullLegs))
        #expect(later.newWorkouts.count == 10 && later.suggestedRoutines.isEmpty)
    }
}
