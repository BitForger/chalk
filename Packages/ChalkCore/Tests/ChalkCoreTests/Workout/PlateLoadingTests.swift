import Foundation
import Testing
@testable import ChalkCore

/// Every catalog exercise that takes plates, so that changing one is a deliberate act.
/// Barbell and EZ bar exercises are loaded as bars, so only the exceptions among those are written out.
private let expected: [PlateLoading: Set<String>] = [
    .bar: ids("""
        Axle_Deadlift Chair_Squat Log_Lift Rickshaw_Deadlift Trap_Bar_Deadlift
        """),
    .smith: ids("""
        Decline_Smith_Press Lunge_Sprint Smith_Incline_Shoulder_Raise
        Smith_Machine_Behind_the_Back_Shrug Smith_Machine_Bench_Press Smith_Machine_Bent_Over_Row
        Smith_Machine_Calf_Raise Smith_Machine_Close-Grip_Bench_Press Smith_Machine_Decline_Press
        Smith_Machine_Hang_Power_Clean Smith_Machine_Hip_Raise Smith_Machine_Hip_Thrust
        Smith_Machine_Incline_Bench_Press
        Smith_Machine_Leg_Press Smith_Machine_One-Arm_Upright_Row Smith_Machine_Overhead_Shoulder_Press
        Smith_Machine_Pistol_Squat Smith_Machine_Reverse_Calf_Raises Smith_Machine_Squat
        Smith_Machine_Stiff-Legged_Deadlift Smith_Machine_Upright_Row Smith_Single-Leg_Split_Squat
        """),
    .sides: ids("""
        Belt_Squat Calf_Press_On_The_Leg_Press_Machine Hack_Squat Hip_Thrust_Machine Leg_Press Leverage_Chest_Press Leverage_Deadlift
        Leverage_Decline_Chest_Press Leverage_High_Row Leverage_Incline_Chest_Press Leverage_Iso_Row Leverage_Lat_Pulldown
        Leverage_Shoulder_Press Leverage_Shrug Lying_Machine_Squat Narrow_Stance_Hack_Squats
        Narrow_Stance_Leg_Press Pendulum_Squat Reverse_Hyperextension Seated_Calf_Raise
        """),
    .single: ids("""
        Atlas_Stone_Trainer Backward_Drag Bear_Crawl_Sled_Drags Bent_Over_One-Arm_Long_Bar_Row
        Bent_Over_Two-Arm_Long_Bar_Row Forward_Drag_with_Press Half-Kneeling_Landmine_Press Landmine_180s
        Landmine_Clean_and_Press Landmine_Hack_Squat Landmine_Lateral_Lunge Landmine_Lateral_Raise
        Landmine_Linear_Jammer Landmine_Press Landmine_Push_Press Landmine_Reverse_Lunge
        Landmine_Romanian_Deadlift Landmine_Rotational_Press Landmine_Single-Leg_Romanian_Deadlift
        Landmine_Split_Squat Landmine_Squat Landmine_Squeeze_Press Landmine_Sumo_Deadlift Landmine_Thruster
        Lying_T-Bar_Row Meadows_Row One-Arm_Landmine_Press One-Arm_Landmine_Row One-Arm_Long_Bar_Row Seated_Head_Harness_Neck_Resistance Single-Arm_Linear_Jammer
        Sled_Drag_-_Harness Sled_Overhead_Backward_Walk Sled_Overhead_Triceps_Extension Sled_Push
        Sled_Reverse_Flye Sled_Row T-Bar_Row_with_Handle Weighted_Pull_Ups Weighted_Squat Wrist_Roller
        """),
]
/// Barbell exercises done holding a plate, with no bar.
private let barbellsWithoutABar = ids("Car_Drivers Weighted_Sissy_Squat")

private func ids(_ text: String) -> Set<String> { Set(text.split(whereSeparator: \.isWhitespace).map(String.init)) }

@MainActor @Suite struct PlateLoadingTests {
    private let catalog = ExerciseCatalog.bundled.exercises

    @Test(arguments: [PlateLoading.bar, .smith, .sides, .single])
    func catalogExercisesByStyle(style: PlateLoading) {
        let found = Set(catalog.filter { exercise in
            exercise.plateLoading == style
                && !(style == .bar && (exercise.equipment == .barbell || exercise.equipment == .ezBar))
        }.map(\.id))
        #expect(found == expected[style])
    }

    @Test func barbellsTakePlatesOnABarUnlessListed() {
        let others = catalog.filter {
            ($0.equipment == .barbell || $0.equipment == .ezBar) && $0.tracking == .weightAndReps
                && ![.bar, .smith, .single].contains($0.plateLoading)
        }
        #expect(Set(others.map(\.id)) == barbellsWithoutABar)
    }

    @Test(arguments: [
        "Leg_Extensions", "Lying_Leg_Curls", "Seated_Leg_Curl", "Machine_Bench_Press", "Butterfly",
        "Cable_Crossover", "Wide-Grip_Lat_Pulldown", "Front_Plate_Raise",
    ])
    func weightStacksAndHeldPlatesHaveNone(id: String) throws {
        #expect(try #require(ExerciseCatalog.bundled[id]).plateLoading == nil)
    }

    @Test func onlyWeightAndRepsTakesPlates() {
        #expect(catalog.allSatisfy { $0.tracking == .weightAndReps || $0.plateLoading == nil })
        let timed = ExerciseDefinition(id: "a", name: "A", equipment: .barbell, tracking: .duration)
        #expect(timed.plateLoading == nil)
    }

    @Test func customExercisesGoByTheirEquipment() {
        let styles = Equipment.allCases.map {
            ExerciseDefinition(id: "a", name: "A", equipment: $0).plateLoading
        }
        let expected: [Equipment: PlateLoading] = [.barbell: .bar, .ezBar: .bar, .plateLoaded: .sides]
        #expect(styles == Equipment.allCases.map { expected[$0] })
    }

    @Test func singleStackIsNotSplitInTwo() {
        let calculator = PlateCalculator(barWeight: 0, plates: WeightUnit.kilograms.commonPlates, stacks: 1)
        let loading = calculator.loading(for: 61.25)
        #expect(loading.perSide == [25, 25, 10, 1.25])
        #expect(loading.total == 61.25)
        #expect(loading.isExact)

        let started = PlateCalculator(barWeight: 10, plates: [20, 15], stacks: 1).loading(for: 41)
        #expect(started.perSide == [15, 15])
        #expect((started.total, started.missing) == (40, 1))
        #expect(PlateCalculator(barWeight: 25, plates: [20], stacks: 1).loading(for: 10).missing == -15)
    }

    @Test func startingWeightsBeginAtNothing() {
        for unit in [WeightUnit.kilograms, .pounds] {
            #expect(unit.commonStartWeights.first == 0)
        }
    }

    @Test func storedAsTextAndOlderTextStillReads() throws {
        #expect(Equipment(rawValue: "plate-loaded machine") == .plateLoaded)
        #expect(Equipment(rawValue: "machine") == .machine)
        let decoded = try JSONDecoder().decode([Equipment].self, from: JSONEncoder().encode([Equipment.plateLoaded]))
        #expect(decoded == [.plateLoaded])
        #expect(Equipment.allCases.firstIndex(of: .plateLoaded) == Equipment.allCases.firstIndex(of: .machine)! + 1)
    }

    @Test func plateLoadedUsesTheBarbellStep() {
        for unit in [WeightUnit.kilograms, .pounds] {
            var steps = WeightSteps(unit: unit)
            steps.barbell = 7
            #expect(steps.step(for: .plateLoaded) == 7)
        }
    }

    @Test func libraryFindsPlateLoadedOnesAndKeepsCustomOnes() throws {
        let container = try ChalkStore.inMemory()
        let library = try ExerciseLibrary(context: container.mainContext)
        let custom = try library.saveCustom(ExerciseDefinition(
            id: "", name: "Belt Squat Machine", equipment: .plateLoaded, isCustom: true))
        try library.reload()
        let found = library.search("", equipment: .plateLoaded)
        #expect(found.contains { $0.id == custom.id && $0.plateLoading == .sides })
        #expect(found.contains { $0.id == "Leg_Press" })
        #expect(!library.search("", equipment: .machine).contains { $0.id == "Leg_Press" })
    }

    /// A plan from a file says nothing about equipment, so it is read off the exercises.
    @Test func plansCountPlateLoadedAsMachine() throws {
        #expect(Equipment.plateLoaded.planKind == .machine)
        // Not one plans know, so only its equipment says what the gym has.
        let custom = ExerciseDefinition(id: "mine", name: "Mine", equipment: .plateLoaded, isCustom: true)
        var day = RoutineDraft()
        day.name = "Day"
        day.add(custom)
        day.add(ExerciseCatalog.bundled["Dumbbell_Bicep_Curl"]!)
        var machine = custom
        machine.equipment = .machine
        var asMachine = RoutineDraft()
        asMachine.name = "Day"
        asMachine.add(machine)
        asMachine.add(ExerciseCatalog.bundled["Dumbbell_Bicep_Curl"]!)
        func swaps(_ draft: RoutineDraft, _ own: ExerciseDefinition) -> [String] {
            PlanRefresher().refreshed([draft], request: nil, avoiding: []) {
                $0 == own.id ? own : ExerciseCatalog.bundled[$0]
            }.swaps.map(\.newID)
        }
        #expect(!swaps(day, custom).isEmpty)
        #expect(swaps(day, custom) == swaps(asMachine, machine))
    }
}
