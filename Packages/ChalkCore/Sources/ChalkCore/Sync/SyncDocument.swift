import Foundation

/// One item as it is synced.
public struct SyncDocument: Equatable, Sendable {
    /// Goes into every record. An older Chalk that edits an item drops the fields it does not know, so raise
    /// this for any field whose loss would matter. A new field must be optional and left out when unset:
    /// otherwise every item gets new bytes and counts as edited after an update.
    public static let currentVersion = 1

    public let key: SyncKey
    /// The item as JSON. The same item always gives the same bytes.
    public let data: Data
    /// Changes whenever `data` does.
    public let digest: String
    /// When the item itself says it was last edited. Only preferences do.
    public let editedAt: Date?
    /// Of a workout that came from another app.
    public let importID: String?

    /// For a downloaded record. Throws if the data cannot be read or is about another item.
    public init(key: SyncKey, data: Data) throws {
        let contents = try SyncContents(kind: key.kind, data: data)
        guard contents.key == key else { throw TransferError.damaged }
        // One in progress is never synced.
        if case .workout(let value) = contents, value.workout.endedAt == nil { throw TransferError.damaged }
        self.init(contents, data: data)
    }

    init(_ contents: SyncContents) throws {
        let contents = contents.normalized
        self.init(contents, data: try contents.encoded())
    }

    private init(_ contents: SyncContents, data: Data) {
        key = contents.key
        self.data = data
        digest = SyncContents.digest(of: data)
        editedAt = if case .preference(let record) = contents { record.updatedAt } else { nil }
        importID = if case .workout(let value) = contents { value.workout.importID } else { nil }
    }

    func contents() throws -> SyncContents {
        try SyncContents(kind: key.kind, data: data).normalized
    }

    /// The digest this item will have here once it is stored. It differs from `digest` when another version of
    /// Chalk wrote the data.
    var storedDigest: String {
        (try? SyncDocument(contents()).digest) ?? digest
    }
}
