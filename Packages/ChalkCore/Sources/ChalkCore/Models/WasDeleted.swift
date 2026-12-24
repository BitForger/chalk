import SwiftData

extension PersistentModel {
    /// Whether the model was deleted, stored or not. A model that was never inserted is not deleted.
    /// SwiftUI can draw a row once more after its model is gone, and reading a relationship then crashes iOS 18.
    public var wasDeleted: Bool {
        isDeleted || (modelContext == nil && persistentModelID.storeIdentifier != nil)
    }
}
