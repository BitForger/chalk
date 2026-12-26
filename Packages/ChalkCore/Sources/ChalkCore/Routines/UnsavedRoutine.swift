import Foundation

/// A routine that is still being edited, kept so that it is there again after iOS closes the app.
public struct UnsavedRoutine: Codable, Equatable, Sendable {
    /// What the editor was opened for. Each has a draft of its own.
    public enum Source: Codable, Hashable, Sendable {
        case new
        case routine(UUID)
        /// A new routine made from a finished workout.
        case workout(UUID)
    }

    public let source: Source
    public var draft: RoutineDraft
    /// Exercises chosen in the picker but not added yet, in the order they were chosen.
    public var pickedIDs: [String]

    public init(source: Source, draft: RoutineDraft, pickedIDs: [String] = []) {
        self.source = source
        self.draft = draft
        self.pickedIDs = pickedIDs
    }
}

/// Keeps unsaved routines in small files of their own, never in the database, where they would look finished.
public struct UnsavedRoutineStore: Sendable {
    private let folder: URL

    public init(
        folder: URL = .applicationSupportDirectory.appending(path: "Unsaved Routines", directoryHint: .isDirectory)
    ) {
        self.folder = folder
    }

    public func save(_ unsaved: UnsavedRoutine) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(unsaved).write(to: url(for: unsaved.source), options: .atomic)
    }

    /// `nil` when there is none, or when its file cannot be read.
    public func load(_ source: UnsavedRoutine.Source) -> UnsavedRoutine? { read(url(for: source)) }

    public func remove(_ source: UnsavedRoutine.Source) {
        // Fails when there is none, which is just as well.
        try? FileManager.default.removeItem(at: url(for: source))
    }

    /// The one edited last.
    public func newest() -> UnsavedRoutine? {
        let key = URLResourceKey.contentModificationDateKey
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [key])) ?? []
        return files
            .map { ($0, (try? $0.resourceValues(forKeys: [key]))?.contentModificationDate ?? .distantPast) }
            .sorted { $0.1 > $1.1 }
            .lazy.compactMap { read($0.0) }.first
    }

    private func read(_ url: URL) -> UnsavedRoutine? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(UnsavedRoutine.self, from: data)
    }

    private func url(for source: UnsavedRoutine.Source) -> URL {
        let name = switch source {
        case .new: "New"
        case .routine(let id): "Routine \(id)"
        case .workout(let id): "Workout \(id)"
        }
        return folder.appending(path: "\(name).json")
    }
}
