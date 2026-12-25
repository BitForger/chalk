import ChalkCore
import ChalkPlanFormat
import Foundation
import Testing

@Suite struct RoundTripTests {
    private func expectRoundTrip(_ file: PlanFile, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let text = try yaml(file)
        #expect(try read(text) == file, "\(text)", sourceLocation: sourceLocation)
    }

    private func plan(_ exercises: [PlanFile.Exercise], custom: [PlanFile.CustomExercise] = []) -> PlanFile {
        PlanFile(
            sharedID: planID, name: "P", request: nil, days: [.init(name: "D", exercises: exercises)],
            customExercises: custom)
    }

    @Test func thePlanOfTheFileTests() throws {
        try expectRoundTrip(strongLegs)
    }

    @Test func supersets() throws {
        let ids = ["Barbell_Squat", "Plank", "Pullups", "Pushups", "Crunches", "Sit-Up"]
        let numbers: [Int?] = [1, 1, 1, 2, 2, nil]
        let file = plan(zip(ids, numbers).map { exercise($0, superset: $1) })
        try expectRoundTrip(file)
        let text = try yaml(file)
        #expect(text.contains("execution_mode: CIRCUIT"))
        #expect(text.contains("execution_mode: SUPERSET"))
    }

    @Test func allSetKindsAndTargets() throws {
        try expectRoundTrip(plan([
            exercise("Barbell_Squat", sets: [
                set(.warmUp, reps: 5...5), set(.drop, reps: 8...12), set(.failure), set(.working),
                set(reps: 1...1), set(seconds: 1.5), set(meters: 1609.344), set(reps: 3...3, seconds: 30, meters: 10),
                set(seconds: 1_000_000), set(meters: 0.0000001),
            ]),
            exercise("Plank", sets: [set()]),
            exercise("Running_Outdoor", sets: [set()]),
        ]))
    }

    @Test func anExerciseWithoutSetsGetsOneEmptySet() throws {
        let file = try read(yaml(plan([exercise("Barbell_Squat", sets: [])])))
        #expect(file.days[0].exercises[0].sets == [set()])
    }

    @Test func aDayWithoutExercisesIsLeftOut() throws {
        var file = strongLegs
        file.days.insert(.init(name: "Rest", notes: "Sleep.", exercises: []), at: 1)
        #expect(try read(yaml(file)) == strongLegs)
    }

    @Test(arguments: [
        "- no", "yes", "No", "null", "~", "1.5", "0x1F", "2024-01-01", "a: b # c", "#", "&x", "*x", "!x", "[1]", "{a}",
        "🏋️ Legs", "first\nsecond", "first\n\n  indented\nlast", "ends with a break\n", "\nstarts with one",
        "  leading spaces", "trailing ", "   \n   ", "tab\there", "a \"quote\" and \\ slash", "it's", "| >",
        "line\u{2028}separator\u{85}x", "\u{FEFF}mark", "\u{0}\u{7}", "---", "...\n---", "x\n---\ny",
        "Stra\u{17E}nji čučanj", "\r\n", "note: *important* & more\nnext",
    ])
    func awkwardText(_ text: String) throws {
        var file = strongLegs
        file.name = text
        file.days[0].name = text
        file.days[0].notes = text
        file.days[0].exercises[0].notes = text
        file.days[0].exercises[0].name = text
        file.customExercises[0].name = text
        file.customExercises[0].instructions = text
        file.days[1].exercises[0].name = text
        try expectRoundTrip(file)
    }

    @Test func manyRandomTexts() throws {
        let pieces = ["a", " ", "\n", ":", "#", "-", "&", "*", "!", "|", ">", "'", "\"", "[", "{", ",", "\t", "?", "%"]
        for _ in 0..<600 {
            var file = strongLegs
            file.days[0].notes = (0..<Int.random(in: 1...12)).map { _ in pieces.randomElement()! }.joined()
            try expectRoundTrip(file)
        }
    }

    @Test func allAnswers() throws {
        var file = strongLegs
        var request = PlanRequest()
        request.goal = .getStronger
        request.focus = .hourglass
        request.daysPerWeek = 6
        request.minutesPerWorkout = 60
        request.experience = .experienced
        request.equipment = []
        file.request = request
        try expectRoundTrip(file)
        request.equipment = [.ezBar, .bodyweight, .kettlebell]
        file.request = request
        try expectRoundTrip(file)
        file.request = nil
        try expectRoundTrip(file)
    }

    /// A custom exercise deleted on the sender's device has only its ID and name.
    @Test func anUndescribedCustomExercise() throws {
        try expectRoundTrip(plan([exercise("custom.gone")]))
    }

    @Test func theExactLayout() throws {
        var file = strongLegs
        file.name = "Strong Start"
        file.request = nil
        file.days = [.init(name: "Lower Body", notes: "Warm up for five minutes first.\nThen lift.", exercises: [
            exercise("Barbell_Squat", superset: 1, notes: "Go as low as is comfortable.",
                     sets: [set(.warmUp, reps: 6...10)]),
            exercise(sledID, superset: 1, sets: [set(meters: 20.5)]),
        ])]
        #expect(try yaml(file) == """
            # Workout plan in OpenSet 1.4, written as YAML. Guide: https://github.com/BitForger/openset-yaml
            openset_version: "1.4"
            type: program
            id: 00000000-0000-0000-0000-000000000002
            name: Strong Start
            x_extensions:
              - x_exercises
              - x_set_type
            phases:
              - name: Strong Start
                workouts:
                  - name: Lower Body
                    note: |-
                      Warm up for five minutes first.
                      Then lift.
                    library:
                      id: free-exercise-db
                    blocks:
                      - series:
                          - execution_mode: SUPERSET
                            exercises:
                              - exercise_id: Barbell_Squat
                                note: Go as low as is comfortable.
                                sets:
                                  - dimensions:
                                      - reps
                                    reps:
                                      type: range
                                      min: 6
                                      max: 10
                                    x_set_type:
                                      type: fixed
                                      value: warm_up
                              - exercise_id: custom.00000000-0000-0000-0000-000000000001
                                sets:
                                  - dimensions:
                                      - distance
                                    distance:
                                      type: fixed
                                      value: 20.5
                                      unit: m
            x_exercises:
              - id: Barbell_Squat
                name: Barbell Squat
              - id: custom.00000000-0000-0000-0000-000000000001
                name: Sled Push
                instructions: Stay low.
                primary_muscles:
                  - quadriceps
                equipment: other
                tracking: distanceAndDuration

            """)
    }

    @Test func nothingPrivateIsInTheFile() throws {
        let text = try yaml(strongLegs)
        for secret in [
            "weight", "load", "PRIVATE", "restSeconds", "avoid", "favorite", "hidden", "completed", "startedAt",
            "createdAt", "record", "history", "author", "date",
        ] {
            #expect(!text.localizedCaseInsensitiveContains(secret), "\(secret) is in the file")
        }
    }

    @Test func tooBigIsNotWritten() {
        var file = strongLegs
        file.days = Array(repeating: file.days[0], count: PlanFile.Limit.days + 1)
        #expect(throws: TransferError.planTooLarge) { try OpenSetPlan.encode(file) }
    }

    @Test func fileNames() {
        #expect(OpenSetPlan.fileName(for: "Push/Pull: A?") == "Push Pull  A.workoutplan")
        #expect(PlanFile.fileName(for: "A") == "A.chalkplan")
    }
}
