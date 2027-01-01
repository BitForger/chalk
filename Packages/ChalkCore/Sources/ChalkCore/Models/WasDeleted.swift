import CoreData
import Foundation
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
private final class ReadCache {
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
            shared.held = [:]
            shared.children = [:]
        }
        return shared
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

extension ModelContext {
    /// Reads a model anew before it is written to. Another context, such as the one iCloud imports with, may have
    /// changed or deleted it: writing to it as it was loaded would undo the change, or go nowhere, and reading a
    /// relationship of a deleted one can crash. `false` when it is gone.
    func refetch<Model: PersistentModel>(_ model: Model) throws -> Bool {
        guard !model.wasDeleted else { return false }
        // Never inserted, so there is nothing to read.
        guard model.modelContext != nil else { return true }
        let id = model.persistentModelID
        return try !fetch(FetchDescriptor<Model>(predicate: #Predicate { $0.persistentModelID == id })).isEmpty
    }
}
