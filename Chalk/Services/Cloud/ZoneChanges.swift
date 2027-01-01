import CloudKit
import Foundation

/// What changed in a record zone since a token, from all of CloudKit's pages.
///
/// Any type of token, because tests cannot make CloudKit's. `Cloud.changes` is the real one.
nonisolated struct ZoneChanges<Token> {
    /// CloudKit answers in pages.
    struct Page {
        var records: [CKRecord]
        var deleted: [CKRecord.ID: CKRecord.RecordType]
        var token: Token
        var moreComing: Bool
    }

    /// Whether `records` is everything in the zone, rather than what changed.
    var isComplete: Bool
    /// Each one once, as it was last, in no order.
    var records: [CKRecord]
    var deleted: [CKRecord.ID: CKRecord.RecordType]
    /// Where the last page ended.
    var token: Token

    /// Reads all pages. Starts over without a token, once, when CloudKit no longer knows the one it was given.
    static func collect(since token: Token?, page: (Token?) async throws -> Page) async throws -> ZoneChanges {
        do {
            return try await collect(from: token, page: page)
        } catch let error as CKError where error.code == .changeTokenExpired && token != nil {
            return try await collect(from: nil, page: page)
        }
    }

    private static func collect(from start: Token?, page: (Token?) async throws -> Page) async throws -> ZoneChanges {
        // A later page replaces what an earlier one said.
        var found: [CKRecord.ID: CKRecord] = [:]
        var deleted: [CKRecord.ID: CKRecord.RecordType] = [:]
        var token = start
        while true {
            try Task.checkCancellation()
            let next = try await page(token)
            for record in next.records {
                found[record.recordID] = record
                deleted[record.recordID] = nil
            }
            for (id, type) in next.deleted {
                found[id] = nil
                deleted[id] = type
            }
            token = next.token
            guard !next.moreComing else { continue }
            return ZoneChanges(
                isComplete: start == nil, records: Array(found.values), deleted: deleted, token: next.token)
        }
    }
}

nonisolated extension Cloud {
    /// `token` is the one an earlier call returned. Without one, or with one that cannot be read, this is everything.
    /// Throws what CloudKit does, so call it inside `mapping`.
    static func changes(
        of zone: CKRecordZone.ID, in scope: CKDatabase.Scope, since token: Data?
    ) async throws -> ZoneChanges<Data> {
        let since = token.flatMap(CKServerChangeToken.read)
        let changes = try await ZoneChanges.collect(since: since) { token in
            let page = try await perform(in: scope) {
                try await $0.recordZoneChanges(inZoneWith: zone, since: token)
            }
            return ZoneChanges<CKServerChangeToken>.Page(
                records: try page.modificationResultsByID.values.map { try $0.get().record },
                deleted: Dictionary(page.deletions.map { ($0.recordID, $0.recordType) }) { _, last in last },
                token: page.changeToken, moreComing: page.moreComing)
        }
        return ZoneChanges(
            isComplete: changes.isComplete, records: changes.records, deleted: changes.deleted,
            token: try changes.token.stored)
    }
}

nonisolated extension CKServerChangeToken {
    /// `nil` if it cannot be read, which means starting over.
    static func read(_ data: Data) -> CKServerChangeToken? {
        try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: data)
    }

    var stored: Data {
        get throws { try NSKeyedArchiver.archivedData(withRootObject: self, requiringSecureCoding: true) }
    }
}
