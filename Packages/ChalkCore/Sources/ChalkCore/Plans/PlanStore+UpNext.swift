import Foundation
import SwiftData

extension PlanStore {
    /// The workout to offer next. With a plan it is that plan's next day, taking the plan used last. Without one
    /// it is the routine after the one done last, in the order they are listed. `nil` when there is none at all.
    public func upNext() throws -> Routine? {
        let plans = try latestFirst()
        for plan in plans {
            if let next = try nextRoutine(in: plan) { return next }
        }

        let planned = Set(plans.flatMap(\.routineIDs))
        let routines = try RoutineStore(context: context).all().filter { !planned.contains($0.id) }
        let dates = try routines.map { try lastFinished(anyOf: [$0.id]) }
        let last = dates.enumerated().filter { $0.element != nil }.max { $0.element! < $1.element! }?.offset
        guard let last else { return routines.first }
        return routines[(last + 1) % routines.count]
    }

    /// The plan used last.
    func current() throws -> TrainingPlan? { try latestFirst().first }

    /// The plan used last comes first.
    private func latestFirst() throws -> [TrainingPlan] {
        let latest = try all().enumerated().map { index, plan in
            // Ties, such as plans never used, go to the one listed first.
            (plan: plan, index: index, date: try lastFinished(anyOf: plan.routineIDs) ?? .distantPast)
        }
        return latest.sorted { ($1.date, $0.index) < ($0.date, $1.index) }.map(\.plan)
    }
}
