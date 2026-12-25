import ChalkCore
import CoreTransferable
import SwiftData
import UniformTypeIdentifiers

extension UTType {
    nonisolated static let chalkPlan = UTType(exportedAs: "dev.bitforger.chalk.plan")
}

/// A plan on its way to the share sheet. The file is only written once it is actually sent.
nonisolated struct SharedPlan: Transferable {
    let id: UUID
    let name: String
    let container: ModelContainer

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .chalkPlan) { plan in
            SentTransferredFile(try await plan.writeFile())
        }
        .suggestedFileName { PlanFile.fileName(for: $0.name) }
    }

    /// Writes the file to a folder of its own, so that it can carry the plan's name.
    @MainActor func writeFile() throws -> URL {
        let context = container.mainContext
        guard let plan = try PlanStore(context: context).all().first(where: { $0.id == id })
        else { throw CocoaError(.fileNoSuchFile) }
        let data = try PlanFile(plan: plan, context: context).encoded()
        let folder = URL.temporaryDirectory.appending(path: "SharedPlans/\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: PlanFile.fileName(for: plan.name))
        try data.write(to: url)
        return url
    }
}
