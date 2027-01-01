import Foundation
import SwiftData

extension PersistentModel {
    /// Whether the model was deleted, stored or not. A model that was never inserted is not deleted.
    /// SwiftUI can draw a row once more after its model is gone, and reading a relationship then crashes iOS 18.
    /// A deletion by another context, such as one arriving from iCloud, is not noticed here.
    public var wasDeleted: Bool {
        isDeleted || (modelContext == nil && persistentModelID.storeIdentifier != nil)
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
