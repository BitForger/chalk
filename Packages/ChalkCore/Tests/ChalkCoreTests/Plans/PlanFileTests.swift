import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@MainActor @Suite struct PlanFileTests {
    final class Disk {
        /// Saves left before the disk is full.
        var savesLeft = Int.max
        func save(_ context: ModelContext) throws {
            guard savesLeft > 0 else { throw CocoaError(.fileWriteOutOfSpace) }
            savesLeft -= 1
            try context.save()
        }
    }

    /// One person's Chalk.
    @MainActor struct Device {
        let disk = Disk()
        let container: ModelContainer
        let library: ExerciseLibrary
        let session: WorkoutSessionStore
        let plans: PlanStore
        let importer: PlanImporter

        init() throws {
            let container = try ChalkStore.inMemory()
            self.container = container
            library = try ExerciseLibrary(context: container.mainContext, save: disk.save)
            session = try WorkoutSessionStore(context: container.mainContext)
            plans = PlanStore(context: container.mainContext, save: disk.save)
            importer = PlanImporter(store: plans, library: library)
        }

        func count<T: PersistentModel>(_ type: T.Type) throws -> Int {
            try ModelContext(container).fetchCount(FetchDescriptor<T>())
        }

        /// What this device would send, after the trip through a file.
        func send(_ plan: TrainingPlan) throws -> PlanFile {
            try PlanFile(data: PlanFile(plan: plan, context: container.mainContext).encoded())
        }
    }

    let sender: Device
    let receiver: Device

    init() throws {
        sender = try Device()
        receiver = try Device()
    }

    private func makeSled() throws -> ExerciseDefinition {
        try sender.library.saveCustom(ExerciseDefinition(
            id: "", name: "Sled Push", primaryMuscles: [.quadriceps], equipment: .other,
            tracking: .distanceAndDuration, instructions: ["Stay low."], isCustom: true))
    }

    /// Two days, with a superset, a warm-up, a range, notes, weights and a custom exercise.
    private func makeDays(custom: ExerciseDefinition) -> [RoutineDraft] {
        var first = RoutineDraft()
        first.name = "Lower"
        first.notes = "Warm up first."
        first.add(ExerciseCatalog.bundled["Barbell_Squat"]!)
        first.add(ExerciseCatalog.bundled["Plank"]!)
        var squat = first.exercises[0]
        squat.notes = "Below parallel."
        squat.sets[0].kind = .warmUp
        squat.sets[0].repsLower = 5
        squat.sets[0].repsUpper = 5
        squat.sets[0].weightKilograms = 61.2345
        squat.addSet()
        squat.sets[1].kind = .working
        squat.sets[1].repsLower = 6
        squat.sets[1].repsUpper = 10
        squat.sets[1].weightKilograms = 123.4567
        squat.usesRepRange = true
        first.update(squat)
        var plank = first.exercises[1]
        plank.sets[0].durationSeconds = 45
        first.update(plank)
        first.supersetWithNext(first.exercises[0].id)

        var second = RoutineDraft()
        second.name = "Conditioning"
        second.add(custom)
        var sled = second.exercises[0]
        sled.sets[0].distanceMeters = 20
        second.update(sled)
        return [first, second]
    }

    private func makePlan() throws -> TrainingPlan {
        try sender.plans.create(name: "Strong Legs", request: PlanRequest(), days: makeDays(custom: makeSled()))
    }

    /// Starts and finishes a routine, with a weight entered.
    @discardableResult
    private func train(_ device: Device, _ routine: Routine, weight: Double = 100) throws -> Workout {
        let workout = try device.session.start(routine)
        let set = workout.orderedExercises[0].orderedSets[0]
        try device.session.edit(workout) { _ in set.weightKilograms = weight }
        try device.session.setCompleted(true, set)
        return try device.session.finish()
    }

    // MARK: The file

    @Test func roundTrip() throws {
        let plan = try makePlan()
        let file = try sender.send(plan)
        #expect(try PlanFile(plan: plan, context: sender.container.mainContext) == file)
        #expect(file.sharedID == plan.sharedID)
        #expect(file.name == "Strong Legs")
        #expect(file.request == PlanRequest())
        #expect(file.hasNotes)
        #expect(file.days.map(\.name) == ["Lower", "Conditioning"])
        #expect(file.days[0].exercises.map(\.superset) == [1, 1])
        #expect(file.customExercises.map(\.name) == ["Sled Push"])

        let added = try receiver.importer.add(file)
        #expect(added.sharedID == plan.sharedID)
        #expect(added.request == PlanRequest())
        #expect(try receiver.send(added) == file)
        let routines = try receiver.plans.routines(of: added)
        let squat = routines[0].orderedExercises[0]
        #expect(squat.exerciseName == "Barbell Squat")
        #expect(squat.notes == "Below parallel.")
        #expect(squat.orderedSets.map(\.kind) == [.warmUp, .working])
        #expect(squat.orderedSets.map(\.targetRepsLower) == [5, 6])
        #expect(squat.orderedSets.map(\.targetRepsUpper) == [5, 10])
        #expect(squat.orderedSets.allSatisfy { $0.weightKilograms == nil })
        #expect(squat.supersetID != nil && squat.supersetID == routines[0].orderedExercises[1].supersetID)
        #expect(routines[0].orderedExercises[1].orderedSets[0].durationSeconds == 45)
        #expect(routines[1].orderedExercises[0].orderedSets[0].distanceMeters == 20)
    }

    @Test func nothingPrivateIsInTheFile() throws {
        let plan = try makePlan()
        let routines = try sender.plans.routines(of: plan)
        try train(sender, routines[0], weight: 187.6543)
        let other = try sender.library.saveCustom(ExerciseDefinition(id: "", name: "PRIVATE-UNUSED", isCustom: true))
        try sender.library.setNote("PRIVATE-NOTE", for: "Barbell_Squat")
        try sender.library.setFavorite(true, for: "Barbell_Squat")
        try sender.library.setRestSeconds(4217.625, for: "Barbell_Squat")
        try sender.library.setHidden(true, for: "Plank")
        try sender.library.setAvoided(true, for: "Barbell_Squat")
        try sender.library.setAvoided(true, for: "PRIVATE-AVOIDED")

        let text = try #require(String(data: PlanFile(plan: plan, context: sender.container.mainContext).encoded(), encoding: .utf8))
        for secret in [
            "61.2345", "123.4567", "187.6543", "weightKilograms", "PRIVATE", other.id, "4217.625", "restSeconds",
            "avoid", "favorite", "hidden", "completed", "startedAt", "createdAt", "record", "history",
            routines[0].id.uuidString, routines[0].orderedExercises[0].id.uuidString,
        ] {
            #expect(!text.localizedCaseInsensitiveContains(secret), "\(secret) is in the file")
        }
    }

    private func object(_ change: (inout [String: Any]) -> Void) throws -> Data {
        let data = try sender.send(makePlan()).encoded()
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        change(&object)
        return try JSONSerialization.data(withJSONObject: object)
    }

    /// A file with one value of the first set, or of the first day, changed.
    private func withSet(_ key: String, _ value: Any) throws -> Data {
        try object { file in
            var days = file["days"] as! [[String: Any]]
            var exercises = days[0]["exercises"] as! [[String: Any]]
            var sets = exercises[0]["sets"] as! [[String: Any]]
            sets[0][key] = value
            exercises[0]["sets"] = sets
            days[0]["exercises"] = exercises
            file["days"] = days
        }
    }

    private func expect(_ error: TransferError, _ data: Data, _ comment: Comment? = nil) {
        #expect(throws: error, comment) { try PlanFile(data: data) }
    }

    @Test func untrustedFilesAreRefused() throws {
        expect(.empty, Data())
        expect(.damaged, Data("not json".utf8))
        expect(.damaged, Data("[1, 2]".utf8))
        expect(.damaged, Data(String(repeating: "[", count: 100_000).utf8))
        expect(.unknownFile, Data(#"{"format":"other","version":1}"#.utf8))
        expect(.damaged, Data(#"{"format":"dev.bitforger.chalk.plan","version":1}"#.utf8))
        expect(.newerPlan, Data(#"{"format":"dev.bitforger.chalk.plan","version":2}"#.utf8))
        expect(.planTooLarge, Data(repeating: 0x20, count: PlanFile.Limit.bytes + 1))
        let valid = try sender.send(makePlan()).encoded()
        expect(.damaged, valid.dropLast(10))

        expect(.planTooLarge, try withSet("repsLower", -1), "negative reps")
        expect(.planTooLarge, try withSet("repsUpper", 1_000_000), "huge reps")
        expect(.planTooLarge, try withSet("durationSeconds", -5), "negative duration")
        expect(.planTooLarge, try withSet("distanceMeters", 1e12), "huge distance")
        expect(.damaged, try withSet("repsLower", 1e30), "beyond Int")
        expect(.damaged, try withSet("repsLower", "NaN"), "text for a number")
        expect(.damaged, try withSet("durationSeconds", "NaN"), "NaN as text")
        let nan = String(decoding: try withSet("durationSeconds", 4321), as: UTF8.self)
        expect(.damaged, Data(nan.replacingOccurrences(of: "4321", with: "NaN").utf8), "bare NaN")
        expect(.damaged, Data(nan.replacingOccurrences(of: "4321", with: "1e999").utf8), "infinity")

        expect(.planTooLarge, try object { $0["name"] = String(repeating: "a", count: 201) })
        expect(.planTooLarge, try object { $0["name"] = "a" + String(repeating: "\u{301}", count: 5_000) })
        expect(.planTooLarge, try object { file in
            let days = file["days"] as! [[String: Any]]
            file["days"] = Array(repeating: days[0], count: 31)
        })
        expect(.damaged, try object { $0["days"] = [Any]() }, "no days")
        expect(.damaged, try object { file in
            var custom = file["customExercises"] as! [[String: Any]]
            custom[0]["exerciseID"] = "Barbell_Squat"
            file["customExercises"] = custom
        }, "would replace a built-in exercise")
    }

    @Test func garbageNeverCrashes() throws {
        let valid = try sender.send(makePlan()).encoded()
        var random = SystemRandomNumberGenerator()
        for _ in 0..<500 {
            var bytes = valid
            for _ in 0..<3 { bytes[Int.random(in: 0..<bytes.count, using: &random)] = .random(in: 0...255) }
            _ = try? PlanFile(data: bytes)
        }
    }

    @Test func unreadableAnswersCostOnlyTheAnswers() throws {
        let data = try object { $0["request"] = ["goal": "somethingNew"] }
        #expect(try PlanFile(data: data).request == nil)
    }

    @Test func anExportTooBigToOpenIsNotWritten() throws {
        var file = try sender.send(makePlan())
        file.days = Array(repeating: file.days[0], count: PlanFile.Limit.days + 1)
        #expect(throws: TransferError.planTooLarge) { try file.encoded() }
    }

    @Test func longNotesAreCutSoTheFileStillOpens() throws {
        var days = makeDays(custom: try makeSled())
        days[0].notes = String(repeating: "é", count: 10_000)
        let plan = try sender.plans.create(name: "Plan", request: nil, days: days)
        #expect(try sender.send(plan).days[0].notes.count == PlanFile.Limit.notes)
    }

    /// Opened files are told apart by this, so a backup must not pass for a plan.
    @Test func onlyPlansSayTheyArePlans() throws {
        #expect(PlanFile.isPlan(try sender.send(makePlan()).encoded()))
        #expect(PlanFile.isPlan(Data(#"{"format":"dev.bitforger.chalk.plan","version":9}"#.utf8)))
        #expect(!PlanFile.isPlan(Data(#"{"format":"dev.bitforger.chalk.backup","version":2}"#.utf8)))
        #expect(!PlanFile.isPlan(Data("Date,Workout Name".utf8)))
    }

    @Test func fileNamesAreSafe() {
        #expect(PlanFile.fileName(for: "Push/Pull: A?") == "Push Pull  A.chalkplan")
        #expect(PlanFile.fileName(for: "../..") == "Workout Plan.chalkplan")
        #expect(PlanFile.fileName(for: " \n ") == "Workout Plan.chalkplan")
        #expect(PlanFile.fileName(for: String(repeating: "🏋️", count: 100)).utf8.count <= 110)
    }

    // MARK: Importing

    @Test func customExercisesKeepTheirIDAndAreReused() throws {
        let plan = try makePlan()
        let file = try sender.send(plan)
        let id = file.customExercises[0].exerciseID
        try receiver.importer.add(file)
        #expect(receiver.library.definition(for: id)?.name == "Sled Push")
        #expect(receiver.library.definition(for: id)?.tracking == .distanceAndDuration)
        #expect(receiver.library.definition(for: id)?.instructions == ["Stay low."])

        // The receiver's own changes to it survive another import.
        var renamed = try #require(receiver.library.definition(for: id))
        renamed.name = "My Sled"
        try receiver.library.saveCustom(renamed)
        let again = try receiver.importer.add(file)
        #expect(try receiver.count(CustomExercise.self) == 1)
        #expect(try receiver.plans.routines(of: again)[1].orderedExercises[0].exerciseName == "My Sled")
    }

    @Test func unknownExercisesAreShownByName() throws {
        var file = try sender.send(makePlan())
        file.days[0].exercises[0].exerciseID = "Hover_Squat"
        file.days[0].exercises[0].name = "Hover Squat"
        file.days[0].exercises[1].exerciseID = "From_The_Future"
        file.days[0].exercises[1].name = ""
        let added = try receiver.importer.add(try PlanFile(data: file.encoded()))
        let exercises = try receiver.plans.routines(of: added)[0].orderedExercises
        #expect(exercises.map(\.exerciseID) == ["Hover_Squat", "From_The_Future"])
        #expect(exercises.map(\.exerciseName) == ["Hover Squat", "From The Future"])
        #expect(try receiver.count(CustomExercise.self) == 1)
    }

    @Test func keepBothGetsANewIdentity() throws {
        let file = try sender.send(makePlan())
        let first = try receiver.importer.add(file)
        #expect(try receiver.importer.existingPlan(for: file) === first)
        let second = try receiver.importer.add(file)
        #expect(second.sharedID != file.sharedID)
        #expect(try receiver.importer.existingPlan(for: file) === first)
        #expect(try receiver.count(TrainingPlan.self) == 2)
    }

    @Test func aFailedExerciseSaveStoresNoPlan() throws {
        let file = try sender.send(makePlan())
        receiver.disk.savesLeft = 0
        #expect(throws: NotCreatedError.self) { try receiver.importer.add(file) }
        #expect(receiver.library.definition(for: file.customExercises[0].exerciseID) == nil)
        receiver.disk.savesLeft = .max
        try receiver.importer.add(file)
        #expect(try receiver.count(CustomExercise.self) == 1)
        #expect(try receiver.count(TrainingPlan.self) == 1)
        #expect(try receiver.count(Routine.self) == 2)
    }

    @Test func aFailedPlanSaveStoresNoHalfPlan() throws {
        let file = try sender.send(makePlan())
        receiver.disk.savesLeft = 1
        #expect(throws: NotCreatedError.self) { try receiver.importer.add(file) }
        #expect(try receiver.count(CustomExercise.self) == 1)
        #expect(try receiver.count(TrainingPlan.self) == 0)
        #expect(try receiver.count(Routine.self) == 0)
        #expect(try receiver.plans.all().isEmpty)
        receiver.disk.savesLeft = .max
        try receiver.importer.add(file)
        #expect(try receiver.count(CustomExercise.self) == 1)
        #expect(try receiver.count(TrainingPlan.self) == 1)
        #expect(try receiver.count(Routine.self) == 2)
    }

    @Test func aFailedReplaceIsStoredWholeByTheNextSave() throws {
        let plan = try makePlan()
        let file = try sender.send(plan)
        let added = try receiver.importer.add(file)
        var update = file
        update.name = "New"
        update.days.removeLast()
        receiver.disk.savesLeft = 0
        #expect(throws: SaveError.self) { try receiver.importer.replace(added, with: update) }
        let stored = try ModelContext(receiver.container).fetch(FetchDescriptor<TrainingPlan>())
        #expect(stored.map(\.name) == ["Strong Legs"])
        #expect(try receiver.count(Routine.self) == 2)
        receiver.disk.savesLeft = .max
        try receiver.plans.rename(added, to: added.name)
        #expect(try receiver.count(Routine.self) == 1)
        #expect(try ModelContext(receiver.container).fetch(FetchDescriptor<TrainingPlan>()).map(\.name) == ["New"])
    }

    // MARK: Two devices

    @Test func anUpdateReplacesThePlanAndKeepsHistory() throws {
        let original = try makePlan()
        let received = try receiver.importer.add(sender.send(original))
        let before = try receiver.plans.routines(of: received)
        let ids = before.map(\.id)
        try train(receiver, before[0])

        var days = try sender.plans.routines(of: original).map(RoutineDraft.init)
        days[0].name = "Lower, Heavier"
        var third = RoutineDraft()
        third.name = "Upper"
        third.add(ExerciseCatalog.bundled["Pullups"]!)
        try sender.plans.replace(original, name: "Strong Legs 2", request: original.request, days: days + [third])

        let update = try sender.send(original)
        let existing = try #require(try receiver.importer.existingPlan(for: update))
        #expect(existing === received)
        try receiver.importer.replace(existing, with: update)

        let after = try receiver.plans.routines(of: existing)
        #expect(existing.name == "Strong Legs 2")
        #expect(after.map(\.name) == ["Lower, Heavier", "Conditioning", "Upper"])
        #expect(Array(after.map(\.id).prefix(2)) == ids)
        #expect(try receiver.count(TrainingPlan.self) == 1)
        #expect(try receiver.count(CustomExercise.self) == 1)
        let history = try ModelContext(receiver.container).fetch(FetchDescriptor<Workout>())
        #expect(history.map(\.routineID) == [ids[0]])
        #expect(history[0].orderedExercises[0].orderedSets[0].weightKilograms == 100)
        #expect(try receiver.plans.nextRoutine(in: existing)?.id == ids[1])
    }

    @Test func replacingDuringAWorkoutLeavesItAlone() throws {
        let file = try sender.send(makePlan())
        let plan = try receiver.importer.add(file)
        let routines = try receiver.plans.routines(of: plan)
        // The day the update drops.
        let workout = try receiver.session.start(routines[1])
        let set = workout.orderedExercises[0].orderedSets[0]
        let routineID = routines[1].id

        var update = file
        update.days.removeLast()
        try receiver.importer.replace(plan, with: update)

        #expect(receiver.session.active === workout)
        #expect(workout.routineID == routineID)
        #expect(workout.orderedExercises.map(\.exerciseName) == ["Sled Push"])
        #expect(set.distanceMeters == 20)
        try receiver.session.setCompleted(true, set)
        _ = try receiver.session.finish()
        #expect(try receiver.count(Workout.self) == 1)
        #expect(try receiver.count(Routine.self) == 1)
    }
}
