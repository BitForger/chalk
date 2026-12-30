import ChalkCore
import CloudKit
import Foundation

nonisolated extension PartnerChanges {
    /// CloudKit answers in pages.
    struct Page<Token> {
        var records: [CKRecord]
        var deleted: [UUID]
        var token: Token
        var moreComing: Bool
    }

    /// Reads all pages. Starts over without a token, once, when CloudKit no longer knows the one it was given.
    static func collect(
        since token: CKServerChangeToken?, page: (CKServerChangeToken?) async throws -> Page<CKServerChangeToken>
    ) async throws -> PartnerChanges {
        let (changes, last) = try await collectPages(since: token, page: page)
        var result = changes
        result.token = try last.stored
        return result
    }

    /// Any type of token, because tests cannot make CloudKit's.
    static func collectPages<Token>(
        since token: Token?, page: (Token?) async throws -> Page<Token>
    ) async throws -> (changes: PartnerChanges, token: Token) {
        do {
            return try await collectPages(from: token, page: page)
        } catch let error as CKError where error.code == .changeTokenExpired && token != nil {
            return try await collectPages(from: nil, page: page)
        }
    }

    private static func collectPages<Token>(
        from start: Token?, page: (Token?) async throws -> Page<Token>
    ) async throws -> (changes: PartnerChanges, token: Token) {
        // `nil` for one that cannot be read. A later page replaces what an earlier one said.
        var found: [UUID: SharedWorkout?] = [:]
        var deleted: Set<UUID> = []
        var token = start
        while true {
            try Task.checkCancellation()
            let next = try await page(token)
            for record in next.records {
                guard let id = SharedRecord.workoutID(of: record.recordID, type: record.recordType) else { continue }
                found.updateValue(SharedRecord.workout(in: record), forKey: id)
                deleted.remove(id)
            }
            for id in next.deleted {
                found[id] = nil
                deleted.insert(id)
            }
            token = next.token
            guard !next.moreComing else { continue }
            let changes = PartnerChanges(
                isComplete: start == nil,
                workouts: found.values.compactMap(\.self).sorted { ($1.startedAt, $1.id) < ($0.startedAt, $0.id) },
                deleted: deleted.sorted(), unreadable: found.filter { $0.value == nil }.keys.sorted())
            return (changes, next.token)
        }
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
