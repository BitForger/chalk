import ChalkCore
import SwiftUI

/// Sends an opened file to the screen for its kind: a plan someone sent, or data to restore or import.
struct OpenedFileSheet: View {
    let file: ChosenFile

    @State private var kind: Kind?

    private enum Kind {
        case plan(Result<PlanFile, any Error>)
        case transfer
    }

    var body: some View {
        switch kind {
        case nil:
            ProgressView("Reading File…")
                .task { kind = await read() }
        case .plan(let plan):
            PlanImportSheet(file: plan)
        case .transfer:
            TransferSheet(file: file)
        }
    }

    private func read() async -> Kind {
        if let data = PlanLink.file(in: file.url) { return .plan(await TransferFileLoader.plan(in: data)) }
        return await TransferFileLoader.plan(at: file.url).map(Kind.plan) ?? .transfer
    }
}
