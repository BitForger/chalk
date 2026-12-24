import ChalkCore
import Foundation
import SwiftData
import Testing
@testable import Chalk

@Suite struct QuantityTests {
    private let german = Locale(identifier: "de_DE")
    private let american = Locale(identifier: "en_US")

    @Test func formatsInTheUsersUnits() {
        #expect(Quantity(kind: .weight, weightUnit: .kilograms, locale: american).string(102.5) == "102.5 kg")
        #expect(Quantity(kind: .weight, weightUnit: .pounds, locale: american).string(225 * WeightUnit.kilogramsPerPound) == "225 lb")
        #expect(Quantity(kind: .volume, weightUnit: .kilograms, locale: american).string(12_345.6) == "12,346 kg")
        #expect(Quantity(kind: .reps, weightUnit: .kilograms).string(1) == "1 rep")
        #expect(Quantity(kind: .reps, weightUnit: .kilograms).string(8) == "8 reps")
        #expect(Quantity(kind: .distance, weightUnit: .kilograms, locale: german).string(5250) == "5,25 km")
        #expect(Quantity(kind: .distance, weightUnit: .kilograms, locale: american).string(1609.344) == "1 mi")
    }

    @Test(arguments: [
        ([80.0, 127.5], [80.0, 100, 120, 140]), ([100], [98, 99, 100, 101, 102]), ([4, 5], [4, 5]), ([0, 0], [0, 1]),
    ])
    func ticksEncloseWeights(values: [Double], expected: [Double]) {
        #expect(Quantity(kind: .weight, weightUnit: .kilograms).ticks(for: values) == expected)
    }

    @Test func keepsLoggedWeightsExact() {
        #expect(Quantity(kind: .weight, weightUnit: .kilograms).string(61.25) == WeightUnit.kilograms.string(fromKilograms: 61.25))
    }

    @Test func shortDistancesUseASmallerUnit() {
        #expect(Quantity(kind: .distance, weightUnit: .kilograms, locale: german).string(20) == "20 m")
        #expect(Quantity(kind: .distance, weightUnit: .kilograms, locale: american).string(18.288) == "20 yd")
        let chart = Quantity(kind: .distance, weightUnit: .kilograms, locale: german, longestDistance: 40)
        #expect(chart.plotted(20) == 20)
    }

    @Test(arguments: [[12_000.0], [12_000, 12_400], [9_000, 41_000]])
    func axisLabelsNeverRepeat(values: [Double]) {
        let quantity = Quantity(kind: .volume, weightUnit: .kilograms, locale: american)
        let ticks = quantity.ticks(for: values)
        #expect(Set(ticks.map { quantity.axisLabel($0, ticks: ticks) }).count == ticks.count)
    }

    @Test func durationTicksReadLikeAClock() {
        let ticks = Quantity(kind: .duration, weightUnit: .kilograms).ticks(for: [45, 130])
        #expect(ticks == [30, 60, 90, 120, 150])
    }

    @Test func describesSets() {
        #expect(LoggedSet(weightKilograms: 100, reps: 5).summary(weightUnit: .kilograms) == "100 kg × 5")
        #expect(LoggedSet(weightKilograms: 0, reps: 12).summary(weightUnit: .kilograms) == "12 reps")
        #expect(LoggedSet(durationSeconds: 90).summary(weightUnit: .kilograms) == "1:30")
    }
}

@MainActor @Suite struct StatisticsLoaderTests {
    @Test(.timeLimit(.minutes(1)))
    func becomesStaleAfterASave() async throws {
        let container = try ChalkStore.inMemory()
        let session = try WorkoutSessionStore(context: container.mainContext)
        let reader = StatisticsReader(container: container)
        let loader = StatisticsLoader<Int>()
        let read = { try await reader.workouts().count }

        await loader.load(read)
        #expect(loader.value == 0)

        let workout = try session.startEmpty()
        let exercise = try session.addExercise(ExerciseCatalog.bundled["Barbell_Squat"]!, to: workout)
        try session.setCompleted(true, exercise.orderedSets[0])
        try session.finish()
        while loader.revision == 0 { try await Task.sleep(for: .milliseconds(10)) }
        await loader.load(read)
        #expect(loader.value == 1)

        let revision = loader.revision
        try session.delete(workout)
        while loader.revision == revision { try await Task.sleep(for: .milliseconds(10)) }
        await loader.load(read)
        #expect(loader.value == 0)
    }

    @Test func keepsTheErrorAndCanRetry() async {
        let loader = StatisticsLoader<Int>()
        await loader.load { throw SessionError.nothingLogged }
        #expect(loader.error as? SessionError == .nothingLogged)
        loader.error = nil // what dismissing the alert does
        #expect(loader.hasFailed)
        loader.retry()
        await loader.load { 3 }
        #expect(loader.value == 3)
        #expect(!loader.hasFailed)
    }
}
