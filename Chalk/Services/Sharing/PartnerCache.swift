import ChalkCore
import Foundation

/// What to remember of partners who are not followed, or not yet.
nonisolated struct PartnerNotes: Codable, Equatable, Sendable {
    /// Someone whose invitation was accepted. iCloud can take a while to list them.
    struct Expected: Codable, Equatable, Sendable {
        let id: Partner.ID
        let since: Date
    }

    var expected: [Expected] = []
    /// Partners who stopped sharing, until the user was told.
    var former: [Partner] = []
}

/// Keeps one file per partner, which can be fetched again, and one with the notes.
///
/// Any file, even a damaged one, shows that the user follows someone. So a damaged file stays until everything has
/// been fetched again.
nonisolated struct PartnerCache: Sendable {
    struct Contents: Sendable {
        var partners: [FollowedPartner] = []
        var notes = PartnerNotes()
        /// Whether there are files that are damaged or cannot be read right now.
        var hasUnreadFiles = false
    }

    let folder: URL

    @concurrent func load() async -> Contents {
        var contents = Contents()
        for url in files() {
            do {
                let data = try Data(contentsOf: url)
                if url.lastPathComponent == notesURL.lastPathComponent {
                    contents.notes = try JSONDecoder().decode(PartnerNotes.self, from: data)
                } else {
                    contents.partners.append(try JSONDecoder().decode(FollowedPartner.self, from: data))
                }
            } catch {
                contents.hasUnreadFiles = true
            }
        }
        return contents
    }

    @concurrent func save(_ partner: FollowedPartner) async throws {
        try write(JSONEncoder().encode(partner), to: url(for: partner.id))
    }

    func save(_ notes: PartnerNotes) throws {
        if notes == PartnerNotes() {
            do { try FileManager.default.removeItem(at: notesURL) } catch CocoaError.fileNoSuchFile {}
        } else {
            try write(JSONEncoder().encode(notes), to: notesURL)
        }
    }

    func remove(_ id: Partner.ID) {
        // Fails when there is none.
        try? FileManager.default.removeItem(at: url(for: id))
    }

    /// Call once everything has been fetched. Removes damaged files that were not replaced.
    func removeAll(except ids: [Partner.ID]) {
        let kept = Set(ids.map { url(for: $0).lastPathComponent } + [notesURL.lastPathComponent])
        for url in files() where !kept.contains(url.lastPathComponent) { try? FileManager.default.removeItem(at: url) }
    }

    private var notesURL: URL { folder.appending(path: "Notes.json") }

    private func files() -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.pathExtension == "json" }
    }

    private func write(_ data: Data, to url: URL) throws {
        var folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // On the folder, because each write replaces the file and what was set on it.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        // Only read while Chalk is open, but a refresh may end just after the device was locked.
        try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    private func url(for id: Partner.ID) -> URL {
        let name = "\(id.ownerName) \(id.zoneName)".addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        return folder.appending(path: "Partner \(name ?? "").json")
    }
}
