import Foundation
import SwiftData
import Testing
@testable import ChalkCore

@MainActor
struct StoreSampleDataTests {
    /// The App Store pictures need Leg Day next and names that the catalog knows, whatever day they are taken on.
    @Test(arguments: 0..<7) func legDayIsNext(daysLater: Int) throws {
        let container = try ChalkStore.inMemory()
        let context = container.mainContext
        let now = Date(timeIntervalSince1970: 1_798_400_000 + Double(daysLater) * 86_400)
        try SampleData.fillForStore(context, now: now)

        #expect(try PlanStore(context: context).upNext()?.name == "Leg Day")
        let workouts = try context.fetch(FetchDescriptor<Workout>())
        #expect(workouts.count > 40)
        #expect(workouts.allSatisfy { $0.startedAt < now })
        let exercises = try context.fetch(FetchDescriptor<RoutineExercise>())
        #expect(exercises.allSatisfy { ExerciseCatalog.bundled[$0.exerciseID] != nil })
    }
}
