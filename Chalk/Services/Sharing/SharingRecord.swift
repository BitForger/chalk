import ChalkCore
import Foundation

/// Exists while this device shares.
struct SharingRecord: Codable, Equatable {
    var ledger: SharingLedger
    /// When something last arrived in iCloud.
    var lastUpload: Date?
}

/// Keeps the record in a file. It is part of device backups, so that a new iPhone carries on sharing.
struct SharingRecordFile {
    let folder: URL

    private var url: URL { folder.appending(path: "Sharing.json") }

    /// `nil` when this device does not share, or when the file cannot be read.
    func load() -> SharingRecord? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SharingRecord.self, from: data)
    }

    func save(_ record: SharingRecord) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // An upload may still be going on after the user has locked the device.
        try JSONEncoder().encode(record)
            .write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func remove() {
        // Fails when there is none. If it stays for another reason, the next upload finds sharing off and tries again.
        try? FileManager.default.removeItem(at: url)
    }
}
