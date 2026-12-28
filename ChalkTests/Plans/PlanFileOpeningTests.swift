import ChalkCore
import Foundation
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import Chalk

@MainActor
struct PlanFileOpeningTests {
    /// Written by hand. `mistake` is put in place of the line that names the day.
    private static func yaml(mistake: String? = nil) -> String {
        """
        openset_version: "1.4"
        type: program
        name: By Hand
        x_exercises:
          - id: my_sled
            name: Yard Sled
            equipment: anti_gravity_rig
            tracking: distanceAndDuration
        phases:
          - name: By Hand
            workouts:
              \(mistake ?? "- name: Day A")
                blocks:
                  - series:
                      - exercises:
                          - exercise_id: Barbell_Squat
                            sets:
                              - reps: {type: fixed, value: 5}
                          - exercise_id: moon_walk
                            name: Moon Walk
                            sets:
                              - reps: {type: fixed, value: 8}
                          - exercise_id: custom.00000000-0000-0000-0000-000000000009
                            sets:
                              - reps: {type: fixed, value: 3}
                          - exercise_id: my_sled
                            sets:
                              - distance: {type: fixed, value: 20, unit: m}

        """
    }

    /// As Chalk sent plans before `.workoutplan`.
    private static let oldPlan = """
        {"customExercises":[],"days":[{"exercises":[{"exerciseID":"Barbell_Squat","name":"Barbell Squat","notes":"",\
        "sets":[{"kind":"working","repsLower":5,"repsUpper":5}]}],"name":"Legs","notes":""}],\
        "format":"dev.bitforger.chalk.plan","name":"Old Plan",\
        "sharedID":"00000000-0000-0000-0000-000000000003","version":1}
        """

    private func makeApp() throws -> AppModel {
        let defaults = try #require(UserDefaults(suiteName: "PlanFileOpeningTests.\(UUID().uuidString)"))
        return try AppModel(container: ChalkStore.inMemory(), settings: AppSettings(defaults: defaults))
    }

    private func open(_ data: Data, as name: String) async throws -> Result<PlanFile, any Error>? {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: name)
        try data.write(to: url)
        return await TransferFileLoader.plan(at: url, languages: ["en"])
    }

    private func error(_ data: Data, as name: String) async throws -> TransferError? {
        guard case .failure(let error) = try await open(data, as: name) else { return nil }
        return error as? TransferError
    }

    /// A plan here with weights in its routine and a finished workout.
    private func storedPlan(in app: AppModel) throws -> TrainingPlan {
        var day = RoutineDraft()
        day.name = "Legs"
        day.add(try #require(app.library.definition(for: "Barbell_Squat")))
        var exercise = try #require(day.exercises.first)
        exercise.sets = [RoutineDraft.ExerciseSet()]
        exercise.sets[0].weightKilograms = 137.5
        exercise.sets[0].repsLower = 5
        exercise.sets[0].repsUpper = 5
        day.update(exercise)
        let plan = try PlanStore(context: app.container.mainContext).create(name: "Heavy Week", request: nil, days: [day])
        // The file holds this ID. A random one contains "137" or "142" now and then.
        plan.sharedID = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))

        let workout = Workout(title: "Finished Before", startedAt: .now - 3600, endedAt: .now)
        app.container.mainContext.insert(workout)
        let done = WorkoutExercise(exerciseID: "Barbell_Squat", exerciseName: "Barbell Squat", sortIndex: 0)
        workout.append(done)
        done.append(WorkoutSet(sortIndex: 0, weightKilograms: 142.5, reps: 4, completedAt: .now - 60))
        try app.container.mainContext.save()
        return plan
    }

    /// The Quick Look preview hands a plan to the app this way.
    @Test func planOpensFromALink() async throws {
        for data in [Data(Self.yaml().utf8), Data(Self.oldPlan.utf8)] {
            let link = try #require(PlanLink.url(for: data))
            #expect(PlanLink.file(in: link) == data)
            var linked = try await TransferFileLoader.plan(in: data, languages: ["en"]).get()
            let opened = try #require(await open(data, as: "Plan.workoutplan")).get()
            // A plan written by hand has no ID and gets a new one each time.
            linked.sharedID = opened.sharedID
            #expect(linked == opened)
        }
        // Every byte, as base64 has signs that mean something else in a link.
        let bytes = Data((0..<4096).map { UInt8(truncatingIfNeeded: $0 * 7 + $0 / 256) })
        #expect(try PlanLink.file(in: #require(PlanLink.url(for: bytes))) == bytes)
    }

    /// Any app or website can open such a link, so it must not lead to replacing all data.
    @Test func linkHoldsNothingButAPlan() async throws {
        let backup = try await TransferStore(container: makeApp().container).backupData()
        for data in [backup, Data("date,exercise".utf8), Data()] {
            guard case .failure = await TransferFileLoader.plan(in: data) else {
                Issue.record("Read \(data.count) bytes that are no plan")
                continue
            }
        }
        #expect(try PlanLink.file(in: #require(URL(string: "chalk://plan?file=%%"))) == Data())
    }

    @Test func otherLinksHoldNoPlan() throws {
        for link in ["chalk://workout", "chalk://history", "https://plan?file=YQ==", "file:///plan"] {
            #expect(try PlanLink.file(in: #require(URL(string: link))) == nil)
        }
        let router = AppRouter()
        router.tab = .history
        router.open(try #require(PlanLink.url(for: Data())), hasWorkout: true)
        #expect(router.tab == .history && !router.isWorkoutOpen)
    }

    @Test func sentFileOpensAgainWithoutWeightsOrHistory() async throws {
        let app = try makeApp()
        let plan = try storedPlan(in: app)

        let url = try await SharedPlan(id: plan.id, container: app.container).writeFile()

        #expect(url.lastPathComponent == "Heavy Week.workoutplan")
        let text = try String(contentsOf: url, encoding: .utf8)
        for secret in ["weight", "137", "142", "Finished Before", "completed", "startedAt"] {
            #expect(!text.localizedCaseInsensitiveContains(secret), "\(secret) is in the file")
        }
        let opened = try #require(await TransferFileLoader.plan(at: url, languages: ["en"])).get()
        #expect(try opened == PlanFile(plan: plan, context: app.container.mainContext))
    }

    @Test(arguments: ["Plan.workoutplan", "Plan.yaml", "Plan.yml", "Plan.json", "Plan.txt", "Plan.chalkplan", "Plan"])
    func anOpenSetPlanIsKnownByWhatItSays(name: String) async throws {
        let file = try #require(await open(Data(Self.yaml().utf8), as: name)).get()
        #expect(file.name == "By Hand")
    }

    @Test(arguments: ["Old.chalkplan", "Old.workoutplan", "Old.json"])
    func anOldPlanFileStillOpens(name: String) async throws {
        let file = try #require(await open(Data(Self.oldPlan.utf8), as: name)).get()
        #expect(file.name == "Old Plan")
        #expect(file.days.first?.exercises.first?.exerciseID == "Barbell_Squat")
    }

    @Test(arguments: ["Export.csv", "Data.json", "Notes.txt"])
    func otherFilesAreNotPlans(name: String) async throws {
        let contents = switch name {
        case "Export.csv": "Date,Workout Name,Exercise Name\n2026-01-01,openset_version,type: program\n"
        case "Data.json": "{\"workouts\": []}"
        default: "Buy chalk."
        }
        #expect(try await open(Data(contents.utf8), as: name) == nil)
    }

    @Test(arguments: ["Backup.chalkbackup", "Backup.json", "Backup.workoutplan", "Backup.chalkplan"])
    func aBackupStaysABackup(name: String) async throws {
        let app = try makeApp()
        let data = try await TransferStore(container: app.container).backupData()
        #expect(try await open(data, as: name) == nil)
    }

    @Test(arguments: ["Plan.workoutplan", "Plan.yaml"])
    func aMistakeIsNamedByItsLine(name: String) async throws {
        let data = Data(Self.yaml(mistake: "- name: \"Day A").utf8)
        guard case .unreadablePlanLine(let line) = try await error(data, as: name) else {
            Issue.record("Expected a line number")
            return
        }
        #expect(line == 12)
    }

    @Test func damagedFilesNamedAsPlansSayWhy() async throws {
        #expect(try await error(Data(), as: "Empty.workoutplan") == .empty)
        #expect(try await error(Data([0xFF, 0xFE, 0x00, 0x81]), as: "Noise.workoutplan") == .damaged)
        #expect(try await error(Data(Self.oldPlan.dropLast(20).utf8), as: "Cut.chalkplan") == .damaged)
        #expect(try await error(Data("just words".utf8), as: "Words.workoutplan") == .unknownFile)
        let huge = Data(repeating: UInt8(ascii: "#"), count: PlanFile.Limit.bytes + 1)
        #expect(try await error(huge, as: "Huge.workoutplan") == .planTooLarge)
        #expect(try await error(Data("theme: dark\ntype: program\n".utf8), as: "Settings.yaml") == .unknownFile)
        // Without the ending, nothing says it was meant as a plan.
        #expect(try await open(Data([0xFF, 0xFE, 0x00, 0x81]), as: "Noise.txt") == nil)
    }

    @Test func aFileThatCannotBeReadSaysSoOnlyIfNamedAsAPlan() async {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let plan = await TransferFileLoader.plan(at: folder.appending(path: "Gone.workoutplan"))
        guard case .failure = plan else {
            Issue.record("Expected a failure")
            return
        }
        #expect(await TransferFileLoader.plan(at: folder.appending(path: "Gone.csv")) == nil)
    }

    @Test func unknownWordsAndExercisesImportToTheEnd() async throws {
        let app = try makeApp()
        let file = try #require(await open(Data(Self.yaml().utf8), as: "Hand.yaml")).get()

        let importer = PlanImporter(context: app.container.mainContext, library: app.library)
        let plan = try importer.add(file)

        let routines = try PlanStore(context: app.container.mainContext).routines(of: plan)
        let exercises = try #require(routines.first).orderedExercises
        #expect(exercises.map(\.exerciseName).contains("Moon Walk"))
        #expect(exercises.count == 4)
        let sled = try #require(app.library.definition(for: "my_sled") ?? app.library.definition(for: exercises[3].exerciseID))
        #expect(sled.name == "Yard Sled")
        #expect(sled.equipment == .other)
    }

    @Test func theFileTypeIsYAMLText() {
        #expect(UTType.workoutPlan.conforms(to: .yaml))
        #expect(UTType.workoutPlan.conforms(to: .text))
        #expect(UTType.workoutPlan.conforms(to: .data))
        #expect(UTType(filenameExtension: "workoutplan") == .workoutPlan)
        #expect(UTType.workoutPlan.preferredMIMEType == "application/yaml")
        #expect(UTType(filenameExtension: "yml")?.conforms(to: .yaml) == true)
        #expect(UTType(filenameExtension: "chalkplan") == .chalkPlan)
    }
}
