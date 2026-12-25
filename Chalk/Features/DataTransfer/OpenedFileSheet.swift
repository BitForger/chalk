import ChalkCore
import SwiftUI

/// Sends an opened file to the screen for its kind: a plan someone sent, or data to restore or import.
struct OpenedFileSheet: View {
    let file: ChosenFile

    @State private var kind: Kind?

    private enum Kind {
        case plan(Result<Data, any Error>)
        case transfer
    }

    var body: some View {
        switch kind {
        case nil:
            ProgressView("Reading File…")
                .task {
                    kind = await TransferFileLoader.planData(at: file.url).map(Kind.plan) ?? .transfer
                }
        case .plan(let data):
            PlanImportSheet(data: data)
        case .transfer:
            TransferSheet(file: file)
        }
    }
}
