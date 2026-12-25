import ChalkCore
@testable import ChalkPlanFormat
import Foundation
import Testing

@Suite struct ForeignTests {
    @Test func aStandaloneWorkout() throws {
        let file = try read("""
            openset_version: "1.0"
            type: workout
            id: leg-day
            name: Leg Day
            note: Go.
            blocks:
              - series:
                  - execution_mode: SEQUENTIAL
                    exercises:
                      - exercise_id: back_squat
                        sets:
                          - dimensions: [reps, load]
                            reps: {type: fixed, value: 5}
                            load: {type: fixed, value: 100, unit: kg}
                            rpe: {type: fixed, value: 8}
            """)
        #expect(file.name == "Leg Day")
        #expect(file.days.map(\.name) == ["Leg Day"])
        #expect(file.days[0].notes == "Go.")
        #expect(file.days[0].exercises[0].exerciseID == "Barbell_Squat")
        #expect(file.days[0].exercises[0].name == "Barbell Squat")
        #expect(file.days[0].exercises[0].sets == [set(reps: 5...5)])
        #expect(file.request == nil)
        // The same text is the same plan next time.
        #expect(file.sharedID == (try read("{openset_version: '1.4', type: workout, id: leg-day, blocks: [{series: [{exercises: [{name: Plank, sets: []}]}]}]}")).sharedID)
    }

    @Test func json() throws {
        let file = try read("""
            {"openset_version": "1.4", "type": "program", "name": "J", "phases": [
              {"name": "a", "workouts": [{"name": "One", "blocks": [{"series": [{"execution_mode": "SEQUENTIAL",
                "exercises": [{"name": "barbell squat", "note": "A\\u2028B \\/ \\ud83d\\ude00",
                  "sets": [{"dimensions": ["reps"], "reps": {"type": "min", "value": 8}}]}]}]}]}]},
              {"name": "b", "workouts": [{"name": "Two", "blocks": [{"series": [{"execution_mode": "EMOM",
                "exercises": [{"name": "Plank", "sets": [{"dimensions": ["reps"], "reps": {"type": "min", "value": 1}}]},
                              {"name": "Pullups", "sets": [{"dimensions": ["reps"], "reps": {"type": "max"}}]}]}]}]}]}]}
            """)
        #expect(file.days.map(\.name) == ["One", "Two"])
        #expect(file.days[0].exercises[0].exerciseID == "Barbell_Squat")
        #expect(file.days[0].exercises[0].notes == "A\u{2028}B / 😀")
        #expect(file.days[0].exercises[0].sets == [set(reps: 8...8)])
        #expect(file.days[1].exercises.map(\.superset) == [1, 1])
        #expect(file.days[1].exercises[0].sets == [set()])
        #expect(file.days[1].exercises[1].sets == [set(.failure)])
    }

    @Test(arguments: [
        (["hr-HR"], "Stražnji čučanj"), (["pt-BR", "en"], "Agachamento"), (["de-DE"], "Back Squat"),
        (["de", "hr"], "Stražnji čučanj"),
    ])
    func localizedNames(languages: [String], expected: String) throws {
        let file = try read(
            """
            openset_version: "1.4"
            type: workout
            name: {hr: Stražnji čučanj, pt-BR: Agachamento, en: Back Squat}
            blocks: [{series: [{exercises: [{name: Plank, sets: []}]}]}]
            """, languages: languages)
        #expect(file.name == expected)
    }

    @Test func anExerciseFromANewerCatalogKeepsItsID() throws {
        let file = try read("""
            openset_version: "1.4"
            type: program
            name: P
            phases: [{name: P, workouts: [{name: D, library: {id: free-exercise-db}, blocks: [{series: [{exercises: [
              {exercise_id: Brand_New_Lift, sets: []}, {exercise_id: Other_New_Lift, sets: []}]}]}]}]}]
            x_exercises: [{id: Brand_New_Lift, name: Brand New Lift!}]
            """)
        #expect(file.days[0].exercises.map(\.exerciseID) == ["Brand_New_Lift", "Other_New_Lift"])
        #expect(file.days[0].exercises.map(\.name) == ["Brand New Lift!", "Other New Lift"])
        #expect(file.customExercises.isEmpty)
    }

    @Test func theSameShortIDFromTwoAppsIsTwoExercises() throws {
        let ids = try ["Sack Crawl", "Nordic Thing"].map { name in
            try program("{exercises: [{exercise_id: ex1, sets: []}]}", extra: "x_exercises: [{id: ex1, name: \(name)}]")
                .days[0].exercises[0].exerciseID
        }
        #expect(ids[0] != ids[1])
    }

    @Test func unknownExercisesBecomeTheUsersOwn() throws {
        let file = try program("""
            {exercises: [
              {exercise_id: nordic_thing, sets: [{dimensions: [duration], duration: {type: fixed, value: 2, unit: min}}]},
              {name: Sack Crawl, sets: [{dimensions: [distance], distance: {type: range, min: 1, max: 2, unit: km}}]},
              {name: SACK crawl, sets: [{dimensions: [reps], reps: {type: amrap}}]},
              {exercise_id: nordic_thing, sets: [{dimensions: [reps], reps: {type: fixed, value: 3}}]}
            ]}
            """)
        let exercises = file.days[0].exercises
        #expect(exercises.map(\.name) == ["nordic thing", "Sack Crawl", "SACK crawl", "nordic thing"])
        #expect(exercises[0].exerciseID.hasPrefix("custom."))
        #expect(exercises[0].exerciseID == exercises[3].exerciseID)
        #expect(exercises[1].exerciseID == exercises[2].exerciseID)
        #expect(file.customExercises.map(\.tracking) == ["duration", "distanceAndDuration"])
        #expect(exercises[0].sets == [set(seconds: 120)])
        #expect(exercises[1].sets == [set(meters: 1000)])
    }

    @Test func units() throws {
        let file = try program("""
            {exercises: [{name: Plank, sets: [
              {dimensions: [duration], duration: {type: fixed, value: 1, unit: h}},
              {dimensions: [distance], distance: {type: fixed, value: 2, unit: mi}},
              {dimensions: [distance], distance: {type: fixed, value: 10, unit: ft}},
              {dimensions: [distance], distance: {type: fixed, value: 10, unit: yd}},
              {dimensions: [distance], distance: {type: amrap}},
              {dimensions: [duration], duration: {type: fixed, value: 1, unit: week}},
              {dimensions: [duration], duration: {type: min, value: 1, unit: min}},
              {dimensions: [reps], reps: {type: range, min: 12, max: 8}}
            ]}]}
            """)
        let sets = file.days[0].exercises[0].sets
        #expect(sets.compactMap(\.durationSeconds) == [3600])
        #expect(sets.compactMap(\.distanceMeters).map { ($0 * 1000).rounded() / 1000 } == [3218.688, 3.048, 9.144])
        #expect(sets.last == set(reps: 8...12))
    }

    @Test func rounds() throws {
        let file = try program("""
            {execution_mode: CIRCUIT, rounds: {type: fixed, value: 3}, exercises: [
              {name: Plank, sets: [{dimensions: [duration], duration: {type: fixed, value: 30, unit: s}}]},
              {name: Pullups, sets: [{dimensions: [reps], reps: {type: fixed, value: 5}}]}
            ]}
            """)
        #expect(file.days[0].exercises.map(\.sets.count) == [3, 3])
        #expect(throws: TransferError.planTooLarge) {
            try program("{rounds: {type: fixed, value: 51}, exercises: [{name: Plank, sets: [{dimensions: [reps]}]}]}")
        }
    }

    @Test func versions() throws {
        let body = "type: workout\nblocks: [{series: [{exercises: [{name: Plank, sets: []}]}]}]"
        #expect(throws: Never.self) { try read("openset_version: '1.9'\n\(body)\nfuture_field: {a: 1}") }
        #expect(throws: TransferError.newerPlan) { try read("openset_version: '2.0'\n\(body)") }
        #expect(throws: TransferError.unknownFile) { try read(body) }
        #expect(throws: TransferError.unknownFile) { try read("openset_version: '1.4'\ntype: recipe") }
        #expect(throws: TransferError.damaged) { try read("openset_version: '1.4'\ntype: program\nname: x") }
    }

    @Test func aMistakeNamesItsLine() {
        func line(_ text: String) -> Int? {
            do { _ = try read(text) } catch TransferError.unreadablePlanLine(let line) { return line } catch {}
            return nil
        }
        let start = "openset_version: \"1.4\"\ntype: workout\n"
        #expect(line(start + "name: a: b\n") == 3)
        #expect(line(start + "name: x\nblocks\nnote: y\n") == 4)
        #expect(line(start + "blocks:\n  - series:\n     bad: 1\n    - x\n") != nil)
        #expect(line(start + "name: \"never ends\nnote: y\n") == 3)
        #expect(line(start + "name: x\nnote: *important*\n") == 4)
        #expect(line(start + "name: x\nname: y\n") != nil)
        #expect(TransferError.unreadablePlanLine(12).errorDescription?.hasPrefix("Line 12 ") == true)
    }

    @Test func isPlan() throws {
        func isPlan(_ text: String) -> Bool { OpenSetPlan.isPlan(Data(text.utf8)) }
        #expect(isPlan(try yaml(strongLegs)))
        #expect(isPlan(#"{"openset_version": "1.4", "type": "workout"}"#))
        #expect(isPlan("openset_version: '3.0'\ntype: program"))
        #expect(isPlan("openset_version: '1.4'\ntype: program\nname: a: b"))
        #expect(!isPlan("openset_version: '1.4'\ntype: recipe"))
        #expect(!isPlan(#"{"format":"dev.bitforger.chalk.backup","version":2,"note":"openset_version"}"#))
        #expect(!isPlan(#"{"format":"dev.bitforger.chalk.plan","version":1}"#))
        #expect(!isPlan("Date,Workout Name,openset_version\n1,2,3"))
        #expect(!isPlan(""))
        #expect(!OpenSetPlan.isPlan(try strongLegs.encoded()))
        #expect(!OpenSetPlan.isPlan(Data(repeating: 0x5B, count: 2_000_000)))
    }

    @Test(arguments: ["minimal", "bodyweight", "conditioning", "strong-start"])
    func theGuidesExamples(name: String) throws {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "workoutplan", subdirectory: "Examples"))
        let data = try Data(contentsOf: url)
        #expect(OpenSetPlan.isPlan(data))
        let file = try OpenSetPlan.decode(data, languages: ["en"])
        // Every exercise is one of Chalk's, or described by the file.
        for exercise in file.days.flatMap(\.exercises) {
            #expect(ExerciseCatalog.bundled[exercise.exerciseID] != nil
                || file.customExercises.contains { $0.exerciseID == exercise.exerciseID })
        }
        // Chalk writes it back as the same plan.
        #expect(try OpenSetPlan.decode(OpenSetPlan.encode(file), languages: ["en"]) == file)
    }

    @Test func wordsChalkDoesNotKnow() throws {
        let file = try program("""
            {exercises: [{exercise_id: custom.a, sets: [
              {dimensions: [reps], x_set_type: {type: fixed, value: cluster}},
              {dimensions: [reps], x_set_type: warm_up}
            ]}]}
            """, extra: """
            x_exercises: [{id: custom.a, name: A, equipment: hoverboard, tracking: vibes,
              primary_muscles: [chest, wings, chest], secondary_muscles: [tail]}]
            """)
        #expect(file.days[0].exercises[0].sets == [set(), set()])
        let made = try #require(file.customExercises.first)
        #expect(made.equipment == "other")
        #expect(made.tracking == "weightAndReps")
        #expect(made.primaryMuscles == ["chest"])
        #expect(made.secondaryMuscles == [])
    }

    @Test func emptyIDsAndBlankNames() throws {
        let body = "openset_version: '1.4'\ntype: workout\nid: ''\nblocks: [{series: [{exercises: [{name: Plank, sets: []}]}]}]"
        #expect(try read(body).sharedID != read(body).sharedID)
        #expect(throws: TransferError.damaged) { try program("{exercises: [{name: '  ', sets: []}]}") }
        #expect(try read(body + "\nname: {en: E, zh-Hans: Z}", languages: ["zh-Hans-CN"]).name == "Z")
        #expect(OpenSetPlan.isPlan(Data("\u{FEFF}openset_version: '1.4'\ntype: \"program\"\nname: a: b".utf8)))
    }

    @Test func theOpenSetLibraryIsCovered() {
        let ids = """
            back_squat front_squat goblet_squat bodyweight_squat leg_press wall_sit deadlift romanian_deadlift \
            hip_thrust kettlebell_swing lunge bulgarian_split_squat step_up calf_raise bench_press \
            incline_bench_press dumbbell_bench_press push_up dip overhead_press lateral_raise pull_up chin_up \
            lat_pulldown barbell_row dumbbell_row seated_row inverted_row bicep_curl tricep_pushdown \
            tricep_extension leg_curl leg_extension plank side_plank crunch sit_up leg_raise farmer_carry \
            sled_push box_jump burpee run sprint treadmill rowing_machine stationary_bike jump_rope swimming elliptical
            """.split(separator: " ").map(String.init)
        #expect(ids.count == 50)
        #expect(Set(ExerciseResolver.openSetLibrary.keys) == Set(ids))
        for case let target? in ExerciseResolver.openSetLibrary.values {
            #expect(ExerciseCatalog.bundled[target] != nil, "\(target) is not in the catalog")
        }
    }

    @Test func libraryIDsOnlyCountForOpenSetsLibrary() throws {
        func id(_ library: String) throws -> String {
            try read("""
                openset_version: "1.4"
                type: workout
                \(library)
                blocks: [{series: [{exercises: [{exercise_id: wall_sit, sets: []}, {exercise_id: push_up, sets: []}]}]}]
                """).days[0].exercises[1].exerciseID
        }
        #expect(try id("") == "Pushups")
        #expect(try id("library: {id: openset-default}") == "Pushups")
        #expect(try id("library: {id: someone-else}").hasPrefix("custom."))
    }
}
