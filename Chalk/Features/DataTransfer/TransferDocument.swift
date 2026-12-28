import ChalkCore
import ChalkPlanFormat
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

    /// The plan, if the file is one going by what it says or by its ending, or why it couldn't be read.
    /// `nil` for anything else. `languages` are the user's, best first.
    @concurrent nonisolated static func plan(
        at url: URL, languages: [String] = Locale.preferredLanguages
    ) async -> Result<PlanFile, any Error>? {
        let ending = url.pathExtension.lowercased()
        // Nothing else Chalk opens is YAML, so such a file is meant as a plan.
        let isNamedPlan = [OpenSetPlan.fileExtension, PlanFile.fileExtension, "yaml", "yml"].contains(ending)
        let data: Data
        do {
            data = try await self.data(at: url)
        } catch {
            // Other files report this from their own screen.
            return isNamedPlan ? .failure(error) : nil
        }
        if OpenSetPlan.isPlan(data) { return Result { try OpenSetPlan.decode(data, languages: languages) } }
        if PlanFile.isPlan(data) { return Result { try PlanFile(data: data) } }
        // A backup with the wrong ending is still a backup.
        guard isNamedPlan, (try? ChalkBackup(data: data)) == nil else { return nil }
        // A damaged plan. The reader that fits says what is wrong, and names the line in YAML.
        return Result {
            ending == PlanFile.fileExtension
                ? try PlanFile(data: data) : try OpenSetPlan.decode(data, languages: languages)
        }
    }

    /// The plan in a link. Unlike a file, a link is never taken for a backup: any app or website can open one.
    @concurrent nonisolated static func plan(
        in data: Data, languages: [String] = Locale.preferredLanguages
    ) async -> Result<PlanFile, any Error> {
        Result { PlanFile.isPlan(data) ? try PlanFile(data: data) : try OpenSetPlan.decode(data, languages: languages) }
    }

    @concurrent nonisolated static func read(
        _ data: Data, weightUnit: WeightUnit?, distanceUnit: DistanceUnit?
    ) async throws -> TransferFile {
        try TransferFile.read(data, weightUnit: weightUnit, distanceUnit: distanceUnit)
    }
}
