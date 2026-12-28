import ChalkCore
import Foundation
import Testing
@testable import Chalk

@MainActor @Suite struct PlateSettingsTests {
    let suite = "chalk.tests.\(UUID())"
    var defaults: UserDefaults { UserDefaults(suiteName: suite)! }

    @Test func everyMachineKeepsItsOwnStartWeightPerUnit() {
        let plates = PlateSettings(defaults: defaults)
        plates.setBase(50, for: .sides, exerciseID: "Leg_Press", unit: .kilograms)
        plates.setBase(25, for: .single, exerciseID: "T-Bar_Row", unit: .pounds)

        let again = PlateSettings(defaults: defaults)
        #expect(again.base(for: .sides, exerciseID: "Leg_Press", unit: .kilograms) == 50)
        #expect(again.base(for: .sides, exerciseID: "Chest_Press", unit: .kilograms) == 0)
        #expect(again.base(for: .sides, exerciseID: "Leg_Press", unit: .pounds) == 0)
        #expect(again.base(for: .single, exerciseID: "T-Bar_Row", unit: .pounds) == 25)
    }

    /// People already have these saved, so the keys must not change.
    @Test func theUsualBarAndThePlatesAreReadFromTheOldKeys() {
        defaults.set(15.0, forKey: "plates.bar.kilograms")
        defaults.set("25.0 1.25", forKey: "plates.missing.kilograms")
        let plates = PlateSettings(defaults: defaults)
        #expect(plates.usualBar(.kilograms) == 15)
        #expect(plates.base(for: .bar, exerciseID: "Barbell_Squat", unit: .kilograms) == 15)
        #expect(plates.base(for: .bar, exerciseID: "Barbell_Squat", unit: .pounds) == 45)
        #expect(!plates.isAvailable(25, unit: .kilograms))
        plates.setAvailable(true, plate: 25, unit: .kilograms)
        #expect(defaults.string(forKey: "plates.missing.kilograms") == "1.25")
    }

    @Test func everyBarbellExerciseCanHaveItsOwnBar() {
        let plates = PlateSettings(defaults: defaults)
        plates.setBase(15, for: .bar, exerciseID: "Curl", unit: .kilograms)
        plates.setBase(0, for: .bar, exerciseID: "Landmine", unit: .kilograms)
        #expect(plates.usualBar(.kilograms) == 20)
        #expect(plates.base(for: .bar, exerciseID: "Squat", unit: .kilograms) == 20)

        plates.setUsualBar(10, unit: .kilograms)
        let again = PlateSettings(defaults: defaults)
        #expect(again.base(for: .bar, exerciseID: "Squat", unit: .kilograms) == 10)
        #expect(again.base(for: .bar, exerciseID: "Curl", unit: .kilograms) == 15)
        #expect(again.base(for: .bar, exerciseID: "Landmine", unit: .kilograms) == 0)
        #expect(again.base(for: .bar, exerciseID: "Curl", unit: .pounds) == 45)
        #expect(again.usualBar(.pounds) == 45)
    }

    @Test func smithMachineExercisesShareOneBar() {
        let plates = PlateSettings(defaults: defaults)
        #expect(plates.base(for: .smith, exerciseID: "Smith_Machine_Squat", unit: .pounds) == 45)
        plates.setBase(20, for: .smith, exerciseID: "Smith_Machine_Squat", unit: .pounds)

        let restored = PlateSettings(defaults: UserDefaults(suiteName: "chalk.tests.\(UUID())"))
        restored.restore(plates.record, mode: .replace)
        for plates in [plates, PlateSettings(defaults: defaults), restored] {
            #expect(plates.base(for: .smith, exerciseID: "Smith_Machine_Bench_Press", unit: .pounds) == 20)
            #expect(plates.base(for: .bar, exerciseID: "Barbell_Squat", unit: .pounds) == 45)
            #expect(plates.base(for: .smith, exerciseID: "Smith_Machine_Squat", unit: .kilograms) == 20)
        }
        let load = plates.load(
            kilograms: WeightUnit.pounds.kilograms(from: 110), style: .smith, exerciseID: "Smith_Machine_Squat",
            unit: .pounds)
        #expect(load.loading.perSide == [45])
        #expect(load.loading.isExact)
        #expect(load.hasBar)
    }

    /// Smith machine exercises were ordinary bar exercises before, each with its own bar.
    @Test func anOlderSmithBarCountsUntilTheSharedOneIsChosen() {
        defaults.set(["Smith_Machine_Squat": 15.0], forKey: "plates.bar.exercise.pounds")
        let plates = PlateSettings(defaults: defaults)
        #expect(plates.base(for: .smith, exerciseID: "Smith_Machine_Squat", unit: .pounds) == 15)
        plates.setBase(30, for: .smith, exerciseID: "Smith_Machine_Bench_Press", unit: .pounds)
        #expect(plates.base(for: .smith, exerciseID: "Smith_Machine_Squat", unit: .pounds) == 30)
    }

    // MARK: Backups

    /// Settings with a value of every sort.
    private func filled() -> PlateSettings {
        let plates = PlateSettings(defaults: UserDefaults(suiteName: "chalk.tests.\(UUID())"))
        plates.setUsualBar(15, unit: .kilograms)
        plates.setBase(0, for: .bar, exerciseID: "Barbell_Curl", unit: .kilograms)
        plates.setBase(50, for: .sides, exerciseID: "Leg_Press", unit: .kilograms)
        plates.setAvailable(false, plate: 25, unit: .kilograms)
        return plates
    }

    @Test func replacingMatchesTheBackupAndIsSaved() {
        let backup = filled().record
        let plates = PlateSettings(defaults: defaults)
        plates.setUsualBar(35, unit: .pounds)
        plates.setBase(10, for: .bar, exerciseID: "Barbell_Squat", unit: .kilograms)
        plates.restore(backup, mode: .replace)
        for plates in [plates, PlateSettings(defaults: defaults)] {
            #expect(plates.record == backup)
            #expect(plates.usualBar(.pounds) == 45)
            #expect(plates.base(for: .bar, exerciseID: "Barbell_Curl", unit: .kilograms) == 0)
            #expect(plates.base(for: .bar, exerciseID: "Barbell_Squat", unit: .kilograms) == 15)
            #expect(!plates.isAvailable(25, unit: .kilograms))
        }
    }

    @Test func mergingFillsInOnlyWhatIsNotChosenYet() {
        let plates = PlateSettings(defaults: defaults)
        plates.setUsualBar(20, unit: .kilograms)
        plates.setBase(40, for: .sides, exerciseID: "Leg_Press", unit: .kilograms)
        plates.restore(filled().record, mode: .merge)
        for plates in [plates, PlateSettings(defaults: defaults)] {
            #expect(plates.usualBar(.kilograms) == 20)
            #expect(plates.base(for: .sides, exerciseID: "Leg_Press", unit: .kilograms) == 40)
            #expect(plates.base(for: .bar, exerciseID: "Barbell_Curl", unit: .kilograms) == 0)
            #expect(!plates.isAvailable(25, unit: .kilograms))
        }
    }

    @Test func aBackupWithoutPlateSettingsChangesNothing() {
        let plates = filled()
        let before = plates.record
        plates.restore(nil, mode: .replace)
        plates.restore(nil, mode: .merge)
        #expect(plates.record == before)
        #expect(PlateSettings(defaults: defaults).record.isEmpty)
    }

    @Test func impossibleWeightsInABackupAreLeftOut() {
        var record = ChalkBackup.PlateRecord()
        record.usualBars = ["kilograms": .infinity, "pounds": -45]
        record.bars = ["kilograms": ["a": .nan, "b": 10], "stones": ["a": 3]]
        record.missingPlates = ["kilograms": [25, 7]]
        let plates = PlateSettings(defaults: defaults)
        plates.restore(record, mode: .replace)
        #expect(plates.usualBar(.kilograms) == 20)
        #expect(plates.usualBar(.pounds) == 45)
        #expect(plates.record.bars == ["kilograms": ["b": 10]])
        #expect(plates.record.missingPlates == ["kilograms": [25]])
    }

    // MARK: Words

    private func load(_ kilograms: Double, _ style: PlateLoading, start: Double = 0) -> PlateLoad {
        let plates = PlateSettings(defaults: defaults)
        if style != .bar { plates.setBase(start, for: style, exerciseID: "machine", unit: .kilograms) }
        return plates.load(kilograms: kilograms, style: style, exerciseID: "machine", unit: .kilograms)
    }

    @Test func wording() {
        #expect(load(82.5, .bar).shortSummary == "each side")
        #expect(load(90, .sides, start: 50).shortSummary == "each side")
        #expect(load(40, .single).shortSummary == "to load")
        #expect(load(20, .bar).shortSummary == "just the bar")
        #expect(load(50, .sides, start: 50).shortSummary == "no plates")
        #expect(load(82, .bar).shortSummary == "Closest: 80 kg")
        #expect(load(21, .bar).shortSummary == "Closest: 20 kg")
        #expect(load(41, .single).shortSummary == "Closest: 40 kg")
    }

    @Test func aWeightUnderTheBarOrTheMachineIsNothingToLoad() {
        #expect(load(10, .bar).shortSummary == "just the bar")
        #expect(load(10, .sides, start: 50).shortSummary == "no plates")
    }

    @Test func voiceOverHearsThePlates() {
        #expect(load(82.5, .bar).spoken == "Plates, 82.5 kg, each side: 25 kg, 5 kg, 1.25 kg")
        #expect(load(25, .single).spoken == "Plates, 25 kg: 25 kg")
        #expect(load(20, .bar).spoken == "Plates, 20 kg: just the bar")
    }
}

@MainActor @Suite struct PlateRowWeightTests {
    let app: AppModel
    let workout: Workout
    let editor: WorkoutEditor
    let exercise: WorkoutExercise

    init() throws {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "chalk.tests.\(UUID())"))
        settings.weightUnit = .kilograms
        app = try AppModel(container: ChalkStore.inMemory(), settings: settings)
        workout = try app.session.startEmpty(title: "Test")
        editor = WorkoutEditor(
            workout: workout, session: app.session, library: app.library, settings: settings,
            restTimer: RestTimer(defaults: UserDefaults(suiteName: "chalk.tests.\(UUID())")))
        editor.add([try #require(app.library.definition(for: "Barbell_Squat"))])
        exercise = try #require(workout.orderedExercises.last)
        editor.addSet(to: exercise)
    }

    private func store(_ kilograms: Double, in index: Int) throws {
        let set = exercise.orderedSets[index]
        try app.session.edit(workout) { _ in
            set.weightKilograms = kilograms
            set.reps = 5
        }
    }

    @Test func noWeightAtAll() {
        #expect(editor.plateKilograms(for: exercise.orderedSets[0]) == nil)
    }

    @Test func aSuggestionCountsWhenNothingIsEntered() throws {
        try store(70, in: 0)
        _ = editor.toggle(exercise.orderedSets[0], in: exercise)
        // The second set offers the weight of the one above.
        #expect(exercise.orderedSets[1].weightKilograms == nil)
        #expect(editor.plateKilograms(for: exercise.orderedSets[1]) == 70)
    }

    @Test func followsTypingInTheShownSetOnly() throws {
        try store(60, in: 0)
        let shown = exercise.orderedSets[0]
        editor.type("100", in: .set(exercise.orderedSets[1].id, .weight))
        #expect(editor.plateKilograms(for: shown) == 60)
        editor.type("90", in: .set(shown.id, .weight))
        #expect(editor.plateKilograms(for: shown) == 90)
        editor.type("", in: .set(shown.id, .weight))
        #expect(editor.plateKilograms(for: shown) == nil)
    }

    @Test func followsTheButtonsBesideTheWeight() throws {
        try store(60, in: 0)
        let shown = exercise.orderedSets[0]
        editor.step(.weight, of: shown, up: true)
        #expect(editor.plateKilograms(for: shown) == 62.5)
    }
}
