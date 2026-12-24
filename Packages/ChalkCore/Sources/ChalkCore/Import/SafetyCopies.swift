import Foundation

/// Backups Chalk makes by itself before replacing data. They stay until the user deletes them.
public struct SafetyCopies: Sendable {
    public struct Copy: Identifiable, Hashable, Sendable {
        public let url: URL
        public let createdAt: Date
        public let byteCount: Int
        public var id: URL { url }
    }

    private let folder: URL

    public init(folder: URL = .applicationSupportDirectory.appending(path: "Safety Copies", directoryHint: .isDirectory)) {
        self.folder = folder
    }

    /// Newest first.
    public func all() throws -> [Copy] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        let keys: Set<URLResourceKey> = [.creationDateKey, .fileSizeKey]
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))
            .filter { $0.pathExtension == ChalkBackup.fileExtension }
            .map { url in
                let values = try url.resourceValues(forKeys: keys)
                return Copy(url: url, createdAt: values.creationDate ?? .distantPast, byteCount: values.fileSize ?? 0)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    public func delete(_ copy: Copy) throws {
        try FileManager.default.removeItem(at: copy.url)
    }

    /// Writes the backup, then reads it back to be sure it can be restored.
    func save(_ backup: ChalkBackup) throws {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let name = ChalkBackup.fileName(for: backup.createdAt)
            var url = folder.appending(path: "\(name).\(ChalkBackup.fileExtension)")
            var number = 2
            while FileManager.default.fileExists(atPath: url.path) {
                url = folder.appending(path: "\(name) \(number).\(ChalkBackup.fileExtension)")
                number += 1
            }
            let data = try backup.encoded()
            try data.write(to: url, options: .atomic)
            guard try Data(contentsOf: url) == data, try ChalkBackup(data: data).workouts.count == backup.workouts.count else {
                throw TransferError.safetyCopyFailed
            }
        } catch {
            throw TransferError.safetyCopyFailed
        }
    }
}

extension ChalkBackup {
    /// `Chalk 2026-01-31 18.30`, without an extension.
    public static func fileName(for date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        func padded(_ value: Int?) -> String { String(format: "%02d", value ?? 0) }
        return "Chalk \(padded(parts.year))-\(padded(parts.month))-\(padded(parts.day)) \(padded(parts.hour)).\(padded(parts.minute))"
    }
}
