import ChalkCore
import ChalkPlanFormat
import SwiftData
import UniformTypeIdentifiers

extension UTType {
    nonisolated static let workoutPlan = UTType(exportedAs: "dev.bitforger.chalk.workoutplan")
    /// What Chalk sent before `.workoutplan`. Those files still open.
    nonisolated static let chalkPlan = UTType(exportedAs: "dev.bitforger.chalk.plan")
}

/// A plan on its way to the share sheet.
nonisolated struct SharedPlan {
    let id: UUID
    let container: ModelContainer

    /// Writes the file to a folder of its own, so that it can carry the plan's name.
    @MainActor func writeFile() async throws -> URL {
        #if DEBUG
        // For UI tests: the file is otherwise ready too soon to see that it is being prepared.
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-slow-plan-file"), arguments.contains("-in-memory") {
            try await Task.sleep(for: .seconds(5))
        }
        #endif
        let context = container.mainContext
        // The plan can be deleted in another window.
        guard let plan = try PlanStore(context: context).all().first(where: { $0.id == id })
        else { throw MissingPlan() }
        return try await Self.write(PlanFile(plan: plan, context: context), named: OpenSetPlan.fileName(for: plan.name))
    }

    @concurrent private static func write(_ file: PlanFile, named name: String) async throws -> URL {
        let data = try OpenSetPlan.encode(file)
        let shared = URL.temporaryDirectory.appending(path: "SharedPlans", directoryHint: .isDirectory)
        removeOldFiles(in: shared)
        let folder = shared.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        try data.write(to: url)
        return url
    }

    /// Recent ones stay: another window, or a transfer still under way, may be reading them.
    private static func removeOldFiles(in shared: URL) {
        let files = FileManager.default
        let old = Date.now.addingTimeInterval(-3600)
        let folders = (try? files.contentsOfDirectory(at: shared, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for folder in folders {
            guard let created = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate, created < old
            else { continue }
            // A file that stays behind only takes space, and the system empties this folder in time.
            try? files.removeItem(at: folder)
        }
    }

    private struct MissingPlan: LocalizedError {
        var errorDescription: String? { String(localized: "This plan was deleted.") }
    }
}
