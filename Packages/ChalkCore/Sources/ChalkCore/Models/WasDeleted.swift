import CoreData
import Foundation
import Observation
import SwiftData
import Synchronization

// Another context, such as the one iCloud imports with, deletes a model without the one on screen noticing: to it the
// model looks as before. iOS 18 traps on reading a value of it that was not loaded yet, which for a child of a
// relationship can be any of them. So screens only get children that were read from the store. That loads their values,
// which stay readable whatever happens to the store next. What was read is kept until something is saved, for lists
// and the workout screen ask many times in one pass.

extension PersistentModel {
    /// Whether the model was deleted, here or by another context, stored or not. A model that was never inserted is
    /// not deleted. SwiftUI can draw a row once more after its model is gone, and reading a relationship then
    /// crashes iOS 18.
    public var wasDeleted: Bool {
        if isDeleted { return true }
        // Never saved, so only its own context knows it.
        guard persistentModelID.storeIdentifier != nil else { return false }
        guard let modelContext else { return true }
        guard isOnScreen else { return false }
        // Handed out by `stored` since the last save, so its values are loaded.
        if ReadCache.current.held[ObjectIdentifier(self)] != nil { return false }
        let id = persistentModelID
        return (try? modelContext.fetchCount(
            FetchDescriptor<Self>(predicate: #Predicate { $0.persistentModelID == id }))) == 0
    }

    /// The ones of `children`, a relationship of this model, that the store still has.
    func stored<Child: PersistentModel>(_ children: [Child]?) -> [Child] {
        let children = children ?? []
        guard isOnScreen, let modelContext else { return children }
        StoreChanges.shared.observe()
        guard !children.isEmpty else { return children }
        let ids = Set(children.map(\.persistentModelID))
        let cache = ReadCache.current
        if let last = cache.children[persistentModelID], last.asked == ids, let found = last.found as? [Child] {
            return found.filter { !$0.isDeleted }
        }
        let asked = Array(ids)
        guard let found = try? modelContext.fetch(
            FetchDescriptor<Child>(predicate: #Predicate { asked.contains($0.persistentModelID) })) else { return [] }
        cache.children[persistentModelID] = (ids, found)
        for child in found { cache.held[ObjectIdentifier(child)] = child }
        return found
    }

    /// Whether this is the context screens read, which outlives changes made elsewhere. Every other one is made, read
    /// and let go in one go, where asking about each relationship would only cost time.
    private var isOnScreen: Bool {
        guard Thread.isMainThread, let modelContext else { return false }
        nonisolated(unsafe) let context = modelContext
        return MainActor.assumeIsolated { context === context.container.mainContext }
    }
}

/// What was read for the screens since the last save to a store. Only the main thread gets here (see `isOnScreen`).
final class ReadCache {
    /// Every model in `children`, and any handed out for the same parent before, kept so that none of their
    /// identities is used again.
    var held: [ObjectIdentifier: any PersistentModel] = [:]
    var children: [PersistentIdentifier: (asked: Set<PersistentIdentifier>, found: [any PersistentModel])] = [:]
    private var seenSaves = 0
    private let saves = SaveCounter()

    private nonisolated(unsafe) static let shared = ReadCache()

    static var current: ReadCache {
        let saves = shared.saves.count.load(ordering: .sequentiallyConsistent)
        if saves != shared.seenSaves {
            shared.seenSaves = saves
            forget()
        }
        return shared
    }

    /// Models have the same identifiers in every container of one store, so those of a container that was replaced
    /// would be found for the models of the new one.
    static func forget() {
        shared.held = [:]
        shared.children = [:]
    }
}

/// Counts the saves of every context, on the thread that saves and before `save` returns. A batch delete saves no
/// context: the store only says later that it changed, and until then what is kept is shown as it was.
private final class SaveCounter: Sendable {
    let count = Atomic<Int>(0)

    init() {
        for name in [NSManagedObjectContext.didSaveObjectsNotification, .NSPersistentStoreRemoteChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                self?.count.add(1, ordering: .sequentiallyConsistent)
            }
        }
    }
}

/// Tells the screens that another context changed the store. iOS 18 does not draw them again by itself, and shows what
/// they read before.
@Observable
public final class StoreChanges {
    nonisolated(unsafe) static let shared = StoreChanges()
    private var count = 0

    /// Every view that read children is drawn again, and reads them anew.
    @MainActor
    public static func show() { shared.count += 1 }

    fileprivate func observe() { _ = count }
}

extension ModelContext {
    /// Reads a model anew before it is written to. Another context, such as the one iCloud imports with, may have
    /// changed or deleted it: writing to it as it was loaded would undo the change, or go nowhere, and reading a
    /// relationship of a deleted one can crash. `false` when it is gone.
    public func refetch<Model: PersistentModel>(_ model: Model) throws -> Bool {
        guard !model.wasDeleted else { return false }
        // Never inserted, so there is nothing to read.
        guard model.modelContext != nil else { return true }
        let id = model.persistentModelID
        return try !fetch(FetchDescriptor<Model>(predicate: #Predicate { $0.persistentModelID == id })).isEmpty
    }
}

// A context of its own cannot ask about each relationship: there are thousands. It can still meet a deletion halfway
// through, so it has to load everything first. Only a fetch of the models themselves does that, not even prefetching
// does, and what was fetched is the same object when a relationship leads to it.
extension ModelContext {
    /// Calls `read` with these exercises' entries in finished workouts, and with their sets and workouts loaded and
    /// kept for as long as it runs.
    public func readingFinishedEntries<T>(
        of exerciseIDs: [String], _ read: ([(entry: WorkoutExercise, workout: Workout)]) throws -> T
    ) throws -> T {
        let entries = try fetch(FetchDescriptor<WorkoutExercise>(
            predicate: #Predicate { exerciseIDs.contains($0.exerciseID) }, sortBy: [SortDescriptor(\.sortIndex)]))
        let sets = try exerciseIDs.flatMap { id in
            try fetch(FetchDescriptor<WorkoutSet>(predicate: #Predicate { $0.exercise?.exerciseID == id }))
        }
        let finished = Dictionary(
            try fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil }))
                .map { ($0.persistentModelID, $0) },
            uniquingKeysWith: { first, _ in first })
        return try withExtendedLifetime(sets) {
            // By its identifier, which is safe to ask for even when the workout is gone.
            try read(entries.compactMap { entry in
                entry.workout.flatMap { finished[$0.persistentModelID] }.map { (entry, $0) }
            })
        }
    }
}
