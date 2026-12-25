import ChalkCore
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    nonisolated static let chalkBackup = UTType(exportedAs: "dev.bitforger.chalk.backup")
    nonisolated static let ironBackup = UTType(importedAs: "com.kabouzeid.ironbackup")
}

/// Finished file contents for `.fileExporter`.
nonisolated struct TransferDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.chalkBackup, .commaSeparatedText]

    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

enum TransferFileLoader {
    /// Reads a file the user chose, which may live outside the app or still be in iCloud.
    @concurrent nonisolated static func data(at url: URL) async throws -> Data {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var result: Result<Data, any Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, error: &coordinationError) { url in
            result = Result { try Data(contentsOf: url) }
        }
        if let coordinationError { throw coordinationError }
        return try result?.get() ?? Data()
    }

    /// The contents if the file is a plan, going by its name or by what it says it is. `nil` for anything else.
    @concurrent nonisolated static func planData(at url: URL) async -> Result<Data, any Error>? {
        let isNamedPlan = url.pathExtension.lowercased() == PlanFile.fileExtension
        do {
            let data = try await data(at: url)
            return isNamedPlan || PlanFile.isPlan(data) ? .success(data) : nil
        } catch {
            // Other files report this from their own screen.
            return isNamedPlan ? .failure(error) : nil
        }
    }

    @concurrent nonisolated static func read(
        _ data: Data, weightUnit: WeightUnit?, distanceUnit: DistanceUnit?
    ) async throws -> TransferFile {
        try TransferFile.read(data, weightUnit: weightUnit, distanceUnit: distanceUnit)
    }
}
