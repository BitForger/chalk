import Foundation
import SwiftData

/// The only place plans are created, changed or deleted.
/// Every call saves before returning. If saving something new fails, it is removed again and `NotCreatedError`
/// is thrown, so the caller can retry. Other changes stay in memory, `SaveError` is thrown, and the next save
/// includes them.
@MainActor
public struct PlanStore {
    let context: ModelContext
    private let save: (ModelContext) throws -> Void
    /// Writes the routines a plan is made of. Its saving calls are not used, so each change here is one save.
    private let routineStore: RoutineStore

    /// The order plans are shown in.
    public static let sortOrder = [SortDescriptor(\TrainingPlan.sortIndex), SortDescriptor(\TrainingPlan.createdAt)]

    public init(context: ModelContext) {
        self.init(context: context) { try $0.save() }
    }

    /// Tests pass their own `save` to make it fail.
    init(context: ModelContext, save: @escaping (ModelContext) throws -> Void) {
        self.context = context
        self.save = save
        routineStore = RoutineStore(context: context, save: save)
    }

    // MARK: Reading

    public func all() throws -> [TrainingPlan] {
        try context.fetch(FetchDescriptor<TrainingPlan>(sortBy: Self.sortOrder))
    }

    /// The plan's routines in order. Deleted ones are left out.
    public func routines(of plan: TrainingPlan) throws -> [Routine] {
        guard !plan.wasDeleted else { return [] }
        var byID = Dictionary(try routineStore.all().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return plan.routineIDs.compactMap { byID.removeValue(forKey: $0) }
    }

    public func plan(containing routineID: UUID) throws -> TrainingPlan? {
        try all().first { $0.routineIDs.contains(routineID) }
    }

    public func plan(sharedID: UUID) throws -> TrainingPlan? {
        try all().first { $0.sharedID == sharedID }
    }

    /// Plans run in order, not by weekday: the routine after the one last finished, or the first.
    public func nextRoutine(in plan: TrainingPlan) throws -> Routine? {
        let routines = try routines(of: plan)
        guard !routines.isEmpty else { return nil }
        let ids = plan.routineIDs
        var last: (index: Int, date: Date)?
        for (index, id) in ids.enumerated() {
            guard let date = try lastFinished(id), date > last?.date ?? .distantPast else { continue }
            last = (index, date)
        }
        guard let last else { return routines.first }
        // Counted over the IDs, so that a routine deleted since it was done still marks its place.
        let following = ids[(last.index + 1)...] + ids[...last.index]
        return following.lazy.compactMap { id in routines.first { $0.id == id } }.first
    }

    /// When the newest finished workout from one of these routines was started.
    func lastFinished(anyOf routineIDs: [UUID]) throws -> Date? {
        try routineIDs.compactMap(lastFinished).max()
    }

    /// When the newest finished workout from a routine was started.
    private func lastFinished(_ routineID: UUID) throws -> Date? {
        let id: UUID? = routineID
        var descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.routineID == id && $0.endedAt != nil },
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first?.startedAt
    }

    /// When the user last decided to carry on with, change or refresh the plan.
    public func lastReview(of plan: TrainingPlan) throws -> Date? {
        guard !plan.wasDeleted else { return nil }
        return try context.reviews(of: plan.id).last?.reviewedAt
    }

    // MARK: Creating

    /// Stores a suggested plan, with a routine for each day. The sets get a rep range and no weight.
    /// - Parameter name: An exercise's display name. The ID is used when it has none.
    @discardableResult
    public func create(_ proposal: PlanProposal, name: (String) -> String?) throws -> TrainingPlan {
        try create(name: proposal.name, request: proposal.request, days: Self.drafts(for: proposal, name: name))
    }

    /// A suggested plan's days as routines: a rep range and no weight.
    private static func drafts(for proposal: PlanProposal, name: (String) -> String?) -> [RoutineDraft] {
        proposal.days.map { day in
            var draft = RoutineDraft()
            draft.name = day.name
            for planned in day.exercises {
                draft.add(ExerciseDefinition(id: planned.exerciseID, name: name(planned.exerciseID) ?? planned.exerciseID))
                guard var exercise = draft.exercises.last else { continue }
                exercise.sets = (0..<max(0, planned.sets)).map { _ in
                    var set = RoutineDraft.ExerciseSet()
                    set.repsLower = planned.repsLower
                    set.repsUpper = planned.repsUpper
                    return set
                }
                draft.update(exercise)
            }
            return draft
        }
    }

    /// Stores a new plan and its routines in one save.
    /// - Parameter sharedID: The identity of a received plan. `nil` for one made here.
    @discardableResult
    public func create(
        name: String, request: PlanRequest?, sharedID: UUID? = nil, days: [RoutineDraft]
    ) throws -> TrainingPlan {
        let firstPlanIndex = (try all().last?.sortIndex ?? -1) + 1
        let firstRoutineIndex = try routineStore.nextSortIndex()
        let routines = days.enumerated().map { offset, day in
            routineStore.insert(day, at: firstRoutineIndex + offset)
        }
        let plan = TrainingPlan(name: Self.trimmed(name), sortIndex: firstPlanIndex)
        context.insert(plan)
        plan.request = request
        plan.routineIDs = routines.map(\.id)
        if let sharedID { plan.sharedID = sharedID }
        do {
            try save(context)
        } catch {
            // Without this, trying again would create the plan twice.
            routines.forEach(context.delete)
            context.delete(plan)
            throw NotCreatedError()
        }
        return plan
    }

    // MARK: Changing

    public func markReviewed(_ plan: TrainingPlan, at date: Date = .now) throws {
        guard try context.refetch(plan) else { return }
        try recordReview(of: plan, at: date)
        try commit()
    }

    /// Saves a freshened plan and marks it reviewed, in one save. The routines keep their IDs and names, and
    /// exercises whose IDs are in the drafts keep their sets and weights.
    /// - Parameter days: A draft for each of the plan's routines, in order.
    public func refresh(_ plan: TrainingPlan, days: [RoutineDraft], at date: Date = .now) throws {
        guard try context.refetch(plan) else { return }
        let existing = try routines(of: plan)
        // A day was added or removed since the preview, so the drafts no longer line up.
        guard existing.count == days.count else { throw PlanChangedError() }
        let stored = try existing.map { try routineStore.starts(of: [$0]) }
        for ((routine, day), starts) in zip(zip(existing, days), stored) {
            var day = day
            day.name = routine.name
            routineStore.write(day, to: routine, starts: starts)
        }
        try recordReview(of: plan, at: date)
        try commit()
    }

    /// Rewrites a plan. Its routines are updated in order and keep their IDs, so workouts done from them
    /// still belong to the plan. Routines are added or deleted at the end when the number of days differs.
    /// A rewritten plan counts as reviewed, in the same save.
    public func replace(
        _ plan: TrainingPlan, name: String, request: PlanRequest?, days: [RoutineDraft], at date: Date = .now
    ) throws {
        guard try context.refetch(plan) else { return }
        let existing = try routines(of: plan)
        // Chosen for the old workouts. The new ones follow the plan.
        let goals = try context.goals(of: existing.map(\.id))
        let starts = try routineStore.starts(of: existing)
        var nextIndex = try routineStore.nextSortIndex()
        var ids: [UUID] = []
        for (index, day) in days.enumerated() {
            if existing.indices.contains(index) {
                routineStore.write(day, to: existing[index])
                ids.append(existing[index].id)
            } else {
                ids.append(routineStore.insert(day, at: nextIndex).id)
                nextIndex += 1
            }
        }
        try deleteUnshared(Array(existing.dropFirst(days.count)), of: plan)
        goals.forEach(context.delete)
        starts.forEach(context.delete)
        plan.name = Self.trimmed(name)
        plan.request = request
        plan.routineIDs = ids
        try recordReview(of: plan, at: date, isRewritten: true)
        try commit()
    }

    /// Puts a suggested plan in this one's place. See `replace(_:name:request:days:at:)`.
    public func replace(
        _ plan: TrainingPlan, with proposal: PlanProposal, at date: Date = .now, name: (String) -> String?
    ) throws {
        try replace(
            plan, name: proposal.name, request: proposal.request,
            days: Self.drafts(for: proposal, name: name), at: date)
    }

    public func rename(_ plan: TrainingPlan, to name: String) throws {
        guard try context.refetch(plan) else { return }
        plan.name = Self.trimmed(name)
        try commit()
    }

    /// Deletes the plan and its routines for good. Workouts are kept. Ask the user first.
    public func delete(_ plan: TrainingPlan) throws {
        // Its routines and reviews may belong to another copy of it by now.
        guard try context.refetch(plan) else { return }
        let reviews = try context.reviews(of: plan.id)
        try deleteUnshared(try routines(of: plan), of: plan)
        reviews.forEach(context.delete)
        context.delete(plan)
        try commit()
    }

    /// Stores the order of the given list, which should hold every plan.
    public func reorder(_ plans: [TrainingPlan]) throws {
        let stored = Set(try all().map(\.persistentModelID))
        for (index, plan) in plans.filter({ stored.contains($0.persistentModelID) }).enumerated() where plan.sortIndex != index { plan.sortIndex = index }
        try commit()
    }

    /// Swaps an exercise everywhere in the plan. Sets and rep ranges stay; weights and start numbers are cleared,
    /// because they belong to the old exercise.
    public func replaceExercise(_ oldID: String, with definition: ExerciseDefinition, in plan: TrainingPlan) throws {
        guard oldID != definition.id, try context.refetch(plan) else { return }
        let swapped = try routines(of: plan).flatMap(\.orderedExercises).filter { $0.exerciseID == oldID }
        let starts = try context.starts(ofSets: swapped.flatMap(\.orderedSets).map(\.id))
        for exercise in swapped {
            exercise.exerciseID = definition.id
            exercise.exerciseName = definition.name
            for set in exercise.orderedSets { set.weightKilograms = nil }
        }
        starts.forEach(context.delete)
        try commit()
    }

    // MARK: Helpers

    private static func trimmed(_ name: String) -> String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Keeps one review per plan, without saving.
    /// - Parameter isRewritten: Whether the plan's workouts were written anew just now.
    private func recordReview(of plan: TrainingPlan, at date: Date, isRewritten: Bool = false) throws {
        let reviews = try context.reviews(of: plan.id)
        let review: PlanReview
        if let newest = reviews.last {
            review = newest
            review.reviewedAt = date
            reviews.dropLast().forEach(context.delete)
        } else {
            review = PlanReview(planID: plan.id, reviewedAt: date)
            context.insert(review)
        }
        if isRewritten { review.planChangedAt = date }
    }

    /// Deletes routines, except those another plan also lists.
    private func deleteUnshared(_ routines: [Routine], of plan: TrainingPlan) throws {
        guard !routines.isEmpty else { return }
        let others = Set(try all().filter { $0 !== plan }.flatMap(\.routineIDs))
        try routineStore.remove(routines.filter { !others.contains($0.id) })
    }

    /// Saves. A change that cannot be saved stays in memory; see `WorkoutSessionStore` for why.
    private func commit() throws {
        do { try save(context) } catch { throw SaveError(underlying: error) }
    }
}
