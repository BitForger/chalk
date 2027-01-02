import Foundation
import SwiftData
import Testing
@testable import ChalkCore

private let strongPlain = """
    Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,Notes,Workout Notes,RPE
    2024-03-04 18:05:32,"Push, heavy",1h 2m,"Bench Press (Barbell)",W,45,10.0,0,0.0,"","Slept ""well""
    and ate",
    2024-03-04 18:05:32,"Push, heavy",1h 2m,"Bench Press (Barbell)",1,135,8,0,0,Paused,,8.5
    2024-03-04 18:05:32,"Push, heavy",1h 2m,"Bench Press (Barbell)",Rest Timer,0,0,0,120.0,,,
    2024-03-04 18:05:32,"Push, heavy",1h 2m,"Bench Press (Barbell)",D,95,12,0,0,,,
    2024-03-04 18:05:32,"Push, heavy",1h 2m,"Bench Press (Barbell)",F,95,0,0,0,,,
    2024-03-04 18:05:32,"Push, heavy",1h 2m,"Pull Up",1,0,7,0,0,,,
    2024-03-04 18:05:32,"Push, heavy",1h 2m,"Pull Up",2,0,0,0,0,,,
    2024-03-06 07:30:00,Cardio,34s,"Running (Treadmill)",1,0,0,3.1,1500,,,
    2024-03-06 07:30:00,Cardio,34s,Plank,1,0,0,0,60,,,
    2024-03-06 07:30:00,Cardio,34s,Mystery Machine,1,5,5,0,0,,,

    """

private let strongSemicolon = """
    "Workout #";"Date";"Workout Name";"Duration (sec)";"Exercise Name";"Set Order";"Weight (kg)";"Reps";"RPE";"Distance (meters)";"Seconds";"Notes";"Workout Notes"
    "1";"2025-02-24 15:10:32";"Rücken; schwer";"2176";"Deadlift (Barbell)";"1";"142,5";"5";"7,5";"";"";"";""
    "1";"2025-02-24 15:10:32";"Rücken; schwer";"2176";"Deadlift (Barbell)";"Note";"";"";"";"";"";"Neuer Gürtel";""
    "2";"2025-02-26 15:10:32";"Lauf";"600";"Running";"1";"";"";"";"5000";"1500.0";"";""
    """

private let strongUnits = """
    Date;Workout Name;Exercise Name;Set Order;Weight;Weight Unit;Reps;RPE;Distance;Distance Unit;Seconds;Notes;Workout Notes;Workout Duration
    2022-02-16 17:40:08;"A";"Overhead Press (Barbell)";1;45;lbs;2;;;;0;"";"";58m
    2022-02-16 17:40:08;"A";"Overhead Press (Barbell)";2;100;kg;2;;;;0;;;58m
    2022-02-16 17:40:08;"A";"Running";1;0;;0;;3;mi.;900;;;58m
    """

private let hevy = """
    "title","start_time","end_time","description","exercise_title","superset_id","exercise_notes","set_index","set_type","weight_kg","reps","distance_km","duration_seconds","rpe"
    "Upper","22 Dec 2025, 08:00","22 Dec 2025, 08:37","Fine","Bench Press (Barbell)",0,"Pause",0,"warmup",40,10,,,
    "Upper","22 Dec 2025, 08:00","22 Dec 2025, 08:37","Fine","Bench Press (Barbell)",0,"Pause",1,"normal",82.5,5,,,8.5
    "Upper","22 Dec 2025, 08:00","22 Dec 2025, 08:37","Fine","Bent Over Row (Barbell)",0,"",0,"dropset",60,8,,,
    "Upper","22 Dec 2025, 08:00","22 Dec 2025, 08:37","Fine","Bent Over Row (Barbell)",,"",0,"failure",60,6,,,
    "Upper","22 Dec 2025, 08:00","22 Dec 2025, 08:37","Fine","Running",,"",0,"normal",,,2.5,900,
    """

private let fitbod = """
    Date,Exercise,Reps,Weight(kg),Duration(s),Distance(m),Incline,Resistance,isWarmup,Note,multiplier
    2026-03-04 17:05:32 +0000,Back Squat, 8,20.5,0.0,0.0,0.0,0.0,true,, 1.0
    2026-03-04 17:05:32 +0000,Back Squat, 5,80.0,0.0,0.0,0.0,0.0,false,Felt good, 1.0
    2026-03-04 17:05:32 +0000,Dumbbell Bench Press, 10,24.5,0.0,0.0,0.0,0.0,false,, 2.0
    2026-03-04 17:05:32 +0000,Dip, 12,0.0,0.0,0.0,0.0,0.0,false,, 1.0
    2026-03-04 17:05:32 +0000,Plank, 0,0.0,65.0,0.0,0.0,0.0,false,, 0.0
    2026-03-04 18:30:00 +0000,Running - Treadmill, 0,0.0,600.0,1900.5,0.0,0.0,false,, 0.0
    """

@Suite struct CSVImportTests {
    let store: TestStore

    init() throws { store = try TestStore() }

    private func date(_ text: String) throws -> Date {
        try Date(text, strategy: Date.ISO8601FormatStyle())
    }

    @Test func strongWithoutUnits() throws {
        let file = try history(strongPlain, weight: .pounds, distance: .miles)
        #expect(file.source == .strong)
        #expect(file.needsWeightUnit && file.needsDistanceUnit)
        #expect(file.skipped == [.restTimer: [5], .noValues: [9]])
        #expect(file.workouts.count == 2)
        let push = file.workouts[0]
        #expect(push.importID == "strong:2024-03-04T18:05:32")
        #expect(push.title == "Push, heavy")
        #expect(push.notes == "Slept \"well\"\nand ate")
        #expect(push.startedAt == (try date("2024-03-04T17:05:32Z")))
        #expect(push.endedAt.timeIntervalSince(push.startedAt) == 3720)
        #expect(push.entries.map(\.exerciseKey) == ["Bench Press (Barbell)", "Pull Up"])
        let bench = push.entries[0]
        #expect(bench.notes == "Paused")
        #expect(bench.sets.map(\.kind) == [.warmUp, .working, .drop, .failure])
        #expect(bench.sets.map(\.reps) == [10, 8, 12, 0])
        #expect(bench.sets[1].weightKilograms == WeightUnit.pounds.kilograms(from: 135))
        #expect(bench.sets[1].rpe == 8.5)
        let run = file.workouts[1].entries[0].sets[0]
        #expect(run.distanceMeters == 3.1 * 1609.344 && run.durationSeconds == 1500 && run.reps == nil)
        #expect(file.workouts[1].endedAt.timeIntervalSince(file.workouts[1].startedAt) == 34)
    }

    @Test func strongWithSemicolonsAndDecimalCommas() throws {
        let windows = Data([0xEF, 0xBB, 0xBF]) + Data(strongSemicolon.replacingOccurrences(of: "\n", with: "\r\n").utf8)
        let file = try history(windows)
        #expect(!file.needsWeightUnit && !file.needsDistanceUnit)
        #expect(file.skipped.isEmpty)
        #expect(file.workouts.map(\.title) == ["Rücken; schwer", "Lauf"])
        let entry = file.workouts[0].entries[0]
        #expect(entry.sets.count == 1)
        #expect(entry.sets[0].weightKilograms == 142.5 && entry.sets[0].rpe == 7.5)
        #expect(entry.notes == "Neuer Gürtel")
        #expect(file.workouts[1].entries[0].sets[0].distanceMeters == 5000)
        #expect(file.workouts[1].endedAt.timeIntervalSince(file.workouts[1].startedAt) == 600)
    }

    @Test func strongWithAUnitOnEachRow() throws {
        let file = try history(strongUnits)
        #expect(!file.needsWeightUnit && !file.needsDistanceUnit)
        let entries = file.workouts[0].entries
        #expect(entries[0].sets.map(\.weightKilograms) == [WeightUnit.pounds.kilograms(from: 45), 100])
        #expect(entries[1].sets[0].distanceMeters == 3 * 1609.344)
    }

    @Test func hevyWithKilograms() throws {
        let file = try history(hevy)
        #expect(file.source == .hevy)
        #expect(file.skipped.isEmpty && !file.needsWeightUnit)
        let workout = try #require(file.workouts.first)
        #expect(workout.importID == "hevy:2025-12-22T08:00:00")
        #expect(workout.startedAt == (try date("2025-12-22T07:00:00Z")))
        #expect(workout.endedAt == (try date("2025-12-22T07:37:00Z")))
        #expect(workout.notes == "Fine")
        #expect(workout.entries.map(\.sets.count) == [2, 1, 1, 1])
        #expect(workout.entries[0].supersetID != nil && workout.entries[0].supersetID == workout.entries[1].supersetID)
        #expect(workout.entries[2].supersetID == nil)
        #expect(workout.entries.map { $0.sets[0].kind } == [.warmUp, .drop, .failure, .working])
        #expect(workout.entries[3].sets[0].distanceMeters == 2500)
    }

    @Test func hevyWithPoundsAndTwelveHourClock() throws {
        let file = try history("""
            title,start_time,end_time,description,exercise_title,superset_id,exercise_notes,set_index,set_type,weight_lbs,reps,distance_miles,duration_seconds,rpe
            A,"Feb 3, 2025, 12:30 PM","Feb 3, 2025, 1:30\u{202F}PM",,Running,,,0,normal,100,,1,60,
            """)
        let workout = try #require(file.workouts.first)
        #expect(workout.startedAt == (try date("2025-02-03T11:30:00Z")))
        #expect(workout.endedAt.timeIntervalSince(workout.startedAt) == 3600)
        #expect(workout.entries[0].sets[0].weightKilograms == 45.359237)
        #expect(workout.entries[0].sets[0].distanceMeters == 1609.344)
    }

    @Test func fitbodHasNoTitleOrEnd() throws {
        let file = try history(fitbod)
        #expect(file.source == .fitbod)
        #expect(file.skipped.isEmpty && !file.needsWeightUnit && !file.needsDistanceUnit)
        #expect(file.workouts.map(\.importID) == ["fitbod:2026-03-04T17:05:32", "fitbod:2026-03-04T18:30:00"])
        let workout = file.workouts[0]
        #expect(workout.title == "")
        #expect(workout.startedAt == (try date("2026-03-04T17:05:32Z")) && workout.endedAt == workout.startedAt)
        #expect(workout.entries.map(\.exerciseKey) == ["Back Squat", "Dumbbell Bench Press", "Dip", "Plank"])
        let squat = workout.entries[0]
        #expect(squat.sets.map(\.kind) == [.warmUp, .working])
        #expect(squat.sets.map(\.reps) == [8, 5] && squat.sets.map(\.weightKilograms) == [20.5, 80])
        #expect(squat.notes == "Felt good")
        // The weight of one dumbbell, not of both.
        #expect(workout.entries[1].sets.map(\.weightKilograms) == [24.5])
        #expect(workout.entries[3].sets[0].durationSeconds == 65 && workout.entries[3].sets[0].reps == nil)
        let run = file.workouts[1].entries[0].sets[0]
        #expect(run.distanceMeters == 1900.5 && run.durationSeconds == 600 && run.reps == nil)
    }

    @Test(arguments: [
        ("Back Squat", "Barbell_Squat"), ("Machine Rear Delt Fly", "Reverse_Machine_Flyes"),
        ("Cable Lateral Raise", "Standing_Low-Pulley_Deltoid_Raise"), ("Deadlift", "Barbell_Deadlift"),
        ("Cable Rope Tricep Extension", "Triceps_Pushdown_-_Rope_Attachment"),
        ("Lat Pulldown", "Wide-Grip_Lat_Pulldown"), ("Lat Pulldown (Cable)", "Wide-Grip_Lat_Pulldown"),
        ("Close Grip Lat Pulldown", "V-Bar_Pulldown"), ("Reverse Grip Lat Pulldown", "Underhand_Cable_Pulldowns"),
        ("Single Arm Lat Pulldown", "One_Arm_Lat_Pulldown"), ("Neutral Grip Lat Pulldown", "Neutral-Grip_Lat_Pulldown"),
        ("Machine Lat Pulldown", "Machine_Lat_Pulldown"), ("Plate Loaded Lat Pulldown", "Leverage_Lat_Pulldown"),
    ])
    func namesFromOtherAppsAreFound(name: String, id: String) async throws {
        let file = try history("Date,Workout Name,Exercise Name,Set Order,Weight,Reps\n2024-05-01 10:00:00,B,\(name),1,50,5")
        let choice = try await store.transfer.plan(file).choices[name]
        #expect(try choice == .existing(#require(ExerciseCatalog.bundled[id])))
    }

    @Test(arguments: [strongPlain, strongSemicolon, strongUnits, hevy, fitbod])
    func importingTwiceAddsNothing(text: String) async throws {
        let file = try history(text)
        let first = try await store.transfer.add(file)
        #expect(first.addedWorkouts == file.workouts.count)
        let before = try await store.transfer.backup()
        // Reading the file again gives new random IDs, as it would for the user.
        let again = try history(text)
        #expect(try await store.transfer.plan(again).isEmpty)
        #expect(try await store.transfer.add(again) == RestoreResult(knownWorkouts: file.workouts.count))
        #expect(try await store.transfer.backup(at: before.createdAt) == before)
    }

    @Test func suggestionsAreCarefulAndCanBeCorrected() async throws {
        let file = try history(strongPlain, weight: .kilograms)
        let plan = try await store.transfer.plan(file)
        func suggestion(_ name: String) -> String? {
            if case .existing(let exercise)? = plan.choices[name] { exercise.id } else { nil }
        }
        #expect(suggestion("Bench Press (Barbell)") == "Barbell_Bench_Press_-_Medium_Grip")
        #expect(suggestion("Pull Up") == "Pullups")
        #expect(suggestion("Running (Treadmill)") == "Running_Treadmill")
        #expect(suggestion("Plank") == "Plank")
        #expect(suggestion("Mystery Machine") == nil)

        let row = try #require(ExerciseCatalog.bundled["Leverage_Iso_Row"])
        _ = try await store.transfer.add(file, choices: ["Mystery Machine": .existing(row), "Pull Up": .new])
        let workouts = try store.workouts()
        #expect(workouts[1].orderedExercises.map(\.exerciseID).contains(row.id))
        let pullUp = workouts[0].orderedExercises[1]
        #expect(pullUp.exerciseID.hasPrefix("custom.") && pullUp.exerciseName == "Pull Up")
        #expect(pullUp.orderedSets[0].weightKilograms == nil)
        #expect(try store.count(CustomExercise.self) == 1)

        // A later export finds the custom exercise made here instead of adding another.
        let later = try history("Date,Workout Name,Exercise Name,Set Order,Weight,Reps\n2024-05-01 10:00:00,B,pull up,1,0,5")
        #expect(try await store.transfer.add(later).addedExercises == 0)
    }

    @Test(arguments: [("Plank", "50"), ("Upright Row", "50"), ("Pull Up (Assisted)", "20"), ("Bench Press", "50")])
    func uncertainNamesStayUnmatched(name: String, weight: String) async throws {
        let file = try history("Date,Workout Name,Exercise Name,Set Order,Weight,Reps\n2024-05-01 10:00:00,B,\(name),1,\(weight),5")
        #expect(try await store.transfer.plan(file).choices[name] == .new)
    }

    @Test func notesOfSkippedRowsAreKept() throws {
        let file = try history("""
            Date,Workout Name,Exercise Name,Set Order,Weight,Reps,Notes,Workout Notes
            2024-05-01 10:00:00,A,Squat,1,0,0,Knee hurt,Slept badly
            2024-05-01 10:00:00,A,Squat,2,100,5,,
            2024-05-01 10:00:00,A,Squat,Rest Timer,0,0,Long rest,
            2024-05-01 10:00:00,A,Curl,1,0,0,Skipped it,
            """)
        #expect(file.workouts.count == 1)
        #expect(file.workouts[0].notes == "Slept badly\nCurl: Skipped it")
        #expect(file.workouts[0].entries.map(\.notes) == ["Knee hurt\nLong rest"])
        #expect(file.skipped == [.noValues: [2, 5], .restTimer: [4]])
    }

    @Test func warmUpsStayWithTheirRound() throws {
        let orders = ["W", "1", "W", "2", "D", "W", "W", "1", "F"]
        let rows = orders.enumerated().map { "2024-05-01 10:00:00,A,Squat,\($1),100,\($0 + 1)" }
        let file = try history("Date,Workout Name,Exercise Name,Set Order,Weight,Reps\n" + rows.joined(separator: "\n"))
        #expect(file.workouts[0].entries.map { $0.sets.map(\.reps) } == [[1, 2, 3, 4, 5], [6, 7, 8, 9]])
    }

    @Test func aCustomExerciseThatWouldHideTheNumbersIsNotSuggested() async throws {
        func wallLean(day: Int, reps: Int, seconds: Int) throws -> ImportedHistory {
            try history("Date,Workout Name,Exercise Name,Set Order,Weight,Reps,Seconds\n2024-05-0\(day) 10:00:00,A,Wall Lean,1,\(reps),\(reps),\(seconds)")
        }
        #expect(try await store.transfer.add(wallLean(day: 1, reps: 5, seconds: 0)).addedExercises == 1)
        #expect(try await store.transfer.add(wallLean(day: 2, reps: 0, seconds: 60)).addedExercises == 1)
        // Now there is one of each kind, and both are found again.
        #expect(try await store.transfer.add(wallLean(day: 3, reps: 5, seconds: 0)).addedExercises == 0)
        #expect(try await store.transfer.add(wallLean(day: 4, reps: 0, seconds: 60)).addedExercises == 0)
        #expect(try store.count(CustomExercise.self) == 2)
    }

    @Test func aliasesPointAtRealExercises() {
        for (name, id) in ExerciseMatcher.aliasNames { #expect(ExerciseCatalog.bundled[id] != nil, "\(name)") }
    }

    @Test func badRowsAreReportedAndTheRestIsKept() throws {
        let file = try history("""
            Date,Workout Name,Exercise Name,Set Order,Weight,Reps
            2024-05-01 10:00:00,A,Squat,1,100,5
            03/04/2024 10:00,A,Squat,2,100,5
            2024-02-31 10:00:00,A,Squat,2,100,5
            2024-05-01 10:00:00,A,Squat,2,heavy,5
            2024-05-01 10:00:00,A,Squat,2,"1,000",5
            2024-05-01 10:00:00,A,Squat,2,100,5.5
            2024-05-01 10:00:00,A,,2,100,5
            2024-05-01 10:00:00,A,Squat,2,10
            """)
        #expect(file.workouts.flatMap(\.entries).flatMap(\.sets).count == 1)
        #expect(file.skipped == [
            .unreadableDate: [3, 4], .unreadableNumber: [5, 6, 7], .noExercise: [8], .wrongColumnCount: [9],
        ])
    }

    @Test func refusesFilesItCannotTrust() {
        #expect(throws: TransferError.unclosedQuote(line: 2)) {
            try history("Date,Workout Name,Exercise Name,Set Order,Weight,Reps\n2024-05-01 10:00:00,\"A,Squat,1,1,1\n2024-05-01 10:00:00,A,Squat,1,1,1")
        }
        #expect(throws: TransferError.unknownColumns) { try history("Name,Age\nA,1") }
        #expect(throws: TransferError.unknownFile) { try history(Data([0x50, 0x4B, 3, 4, 0, 0, 0])) }
        #expect(throws: TransferError.empty) { try history(" \n") }
    }

    @Test func readsNumbers() {
        #expect(CSVTable.number("1,234.5", commaIsDecimal: false) == 1234.5)
        #expect(CSVTable.number("1.234,5", commaIsDecimal: true) == 1234.5)
        #expect(CSVTable.number("72,125", commaIsDecimal: true) == 72.125)
        #expect(CSVTable.number("72,5", commaIsDecimal: false) == 72.5)
        #expect(CSVTable.number("nan", commaIsDecimal: false) == nil)
        #expect(CSVTable.number("1.2.3", commaIsDecimal: false) == nil)
    }

    @Test func oldLineEndingsAndUTF16() throws {
        let text = "Date,Workout Name,Exercise Name,Set Order,Weight,Reps\r2024-05-01 10:00:00,Ä,Squat,1,100,5\r"
        #expect(try history(text).workouts.first?.title == "Ä")
        #expect(try history(text.data(using: .utf16)!).workouts.first?.title == "Ä")
        #expect(try history(text.data(using: .windowsCP1252)!).workouts.first?.title == "Ä")
    }

    @Test func readsMonthNamesInTheUsersLanguage() {
        let german = CSVDateReader(timeZone: .gmt, locale: Locale(identifier: "de_DE"))
        #expect(german.read("22 Dez. 2025, 08:00")?.key == "2025-12-22T08:00:00")
        #expect(german.read("22 Dec 2025, 08:00")?.key == "2025-12-22T08:00:00")
        #expect(german.read("2024-01-15T10:30:00+02:00")?.date == Date(timeIntervalSince1970: 1_705_307_400))
        #expect(german.read("22/12/2025 08:00") == nil)
    }

    @Test func exportQuotesTextAndStopsFormulas() async throws {
        let context = ModelContext(store.container)
        let workout = Workout(title: "=HYPERLINK(\"x\")", startedAt: Date(timeIntervalSince1970: 0), endedAt: Date(timeIntervalSince1970: 60))
        workout.notes = "a,\nb"
        context.insert(workout)
        let exercise = WorkoutExercise(exerciseID: "x", exerciseName: "-Row")
        exercise.notes = " +1"
        exercise.workout = workout
        let set = WorkoutSet(kind: .warmUp, weightKilograms: 45.359237, reps: 5, completedAt: Date(timeIntervalSince1970: 30))
        set.rpe = 7.5
        set.exercise = exercise
        try context.save()

        let data = WorkoutCSV.data(for: try await store.transfer.backup(), timeZone: testZone)
        let table = try CSVTable(data: data)
        #expect(table.header == WorkoutCSV.columns)
        #expect(table.rows.map(\.fields) == [[
            "'=HYPERLINK(\"x\")", "1970-01-01T01:00:00+01:00", "1970-01-01T01:01:00+01:00", "a,\nb",
            "1", "'-Row", "x", "' +1", "", "1", "warmUp", "45.359", "100", "5", "", "", "7.5", "1970-01-01T01:00:30+01:00",
        ]])
        #expect(WorkoutCSV.safe("\t=1").hasPrefix("\"'"))
        #expect(WorkoutCSV.safe("@a") == "'@a" && WorkoutCSV.safe("Row - Cable") == "Row - Cable")
    }
}
