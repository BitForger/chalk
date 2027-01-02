import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@MainActor @Suite struct AvoidedAndWeightStepsTests {
    @Test func avoidingIsStoredAndDuplicatesAreHarmless() throws {
        let container = try ChalkStore.inMemory()
        let context = container.mainContext
        for _ in 1...2 {
            let preference = ExercisePreference(exerciseID: "Plank")
            preference.isAvoided = true
            context.insert(preference)
        }
        try context.save()
        let library = try ExerciseLibrary(context: context)
        #expect(library.avoidedIDs == ["Plank"])
        try library.setAvoided(true, for: "Pullups")
        try library.setAvoided(true, for: "Pullups")
        #expect(library.isAvoided("Pullups"))
        try library.setAvoided(false, for: "Plank")
        #expect(!library.isAvoided("Plank"))
        #expect(try ExerciseLibrary(context: ModelContext(container)).avoidedIDs == ["Pullups"])
    }

    @Test func aFailedAvoidIsKeptAndSavedLater() throws {
        struct Full: Error {}
        var isFull = true
        let container = try ChalkStore.inMemory()
        let library = try ExerciseLibrary(context: container.mainContext) {
            if isFull { throw Full() }
            try $0.save()
        }
        #expect(throws: SaveError.self) { try library.setAvoided(true, for: "Plank") }
        #expect(library.isAvoided("Plank"))
        isFull = false
        try library.setAvoided(true, for: "Plank")
        #expect(try ModelContext(container).fetch(FetchDescriptor<ExercisePreference>()).map(\.isAvoided) == [true])
    }

    @Test func weightStepsAreKeptPerUnit() throws {
        let name = "chalk.tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        settings.weightUnit = .kilograms
        #expect([Equipment.dumbbell, .machine, .cable, .barbell, .ezBar, .kettlebell, .other]
            .map(settings.weightSteps.step) == [2, 5, 5, 2.5, 2.5, 4, 2])
        settings.weightSteps.dumbbell = 1
        settings.weightUnit = .pounds
        #expect([Equipment.dumbbell, .machine, .barbell, .kettlebell].map(settings.weightSteps.step) == [5, 10, 5, 10])
        settings.weightSteps.machine = 15
        settings.weightSteps.barbell = 0

        let again = AppSettings(defaults: defaults)
        #expect(again.weightSteps.unit == .pounds)
        #expect((again.weightSteps.machine, again.weightSteps.barbell) == (15, 5))
        again.weightUnit = .kilograms
        #expect((again.weightSteps.dumbbell, again.weightSteps.machine) == (1, 5))
    }
}
