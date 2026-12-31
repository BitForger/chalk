import ChalkCore
import Foundation

/// What this device shares from one iCloud account.
struct SharingRecord: Codable, Equatable {
    var ledger: SharingLedger
    /// When something last arrived in iCloud.
    var lastUpload: Date?
}

/// Why this device no longer shares although the user did not end it here.
enum SharingEnding: String, Codable {
    /// The zone or its share is gone, for example because sharing was ended on another device.
    case notShared
    /// The user is signed in to another iCloud account. The earlier one still shares.
    case otherAccount

    var error: SharingError {
        switch self {
        case .notShared: .notShared
        case .otherAccount: .otherAccount
        }
    }
}

/// Everything this device remembers about sharing.
struct SharingMemory: Codable, Equatable {
    /// By iCloud account. That of an earlier account stays: its copies are still in iCloud, and once the user returns to
    /// it, this device has to know which of them it may delete.
    private var records: [String: SharingRecord] = [:]
    /// The account this device shares from now. `nil` while it does not share.
    private(set) var account: String?
    /// Until the user has seen it or shares again.
    var ending: SharingEnding?

    var current: SharingRecord? { account.flatMap { records[$0] } }
    var isEmpty: Bool { records.isEmpty && ending == nil }

    subscript(account: String) -> SharingRecord? { records[account] }

    /// Carries on with the record of this account if there is one.
    mutating func share(from account: String) {
        if records[account] == nil { records[account] = SharingRecord(ledger: SharingLedger(accountID: account)) }
        self.account = account
    }

    /// This device no longer shares, but keeps the record.
    mutating func pause() { account = nil }

    /// For when nothing is left in iCloud.
    mutating func forget(_ account: String) {
        records[account] = nil
        if self.account == account { self.account = nil }
    }

    /// Does nothing if the account has been forgotten.
    mutating func update(_ account: String, _ change: (inout SharingRecord) -> Void) {
        guard var record = records[account] else { return }
        change(&record)
        records[account] = record
    }
}

/// Keeps the memory in one file, so that the account and the reason for an ending always fit the records. It is part of
/// device backups, so that a new iPhone carries on sharing.
struct SharingFile {
    let folder: URL

    private var url: URL { folder.appending(path: "Sharing.json") }

    /// `nil` when there is nothing to remember, or when the file cannot be read.
    func load() -> SharingMemory? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SharingMemory.self, from: data)
    }

    func save(_ memory: SharingMemory) throws {
        guard !memory.isEmpty else { return try remove() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // An upload may still be going on after the user has locked the device.
        try JSONEncoder().encode(memory)
            .write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func remove() throws {
        do { try FileManager.default.removeItem(at: url) } catch CocoaError.fileNoSuchFile {}
    }
}
