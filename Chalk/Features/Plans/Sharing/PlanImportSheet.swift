import ChalkCore
import SwiftData
import SwiftUI

/// Shows a received plan and adds it once the user agrees.
struct PlanImportSheet: View {
    /// The plan in the file, or why it couldn't be read.
    let file: Result<PlanFile, any Error>

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var phase = Phase.reading
    @State private var error: (any Error)?

    private enum Phase {
        case reading
        /// With the name of the plan here that the file would update.
        case preview(PlanFile, [RoutineDraft], existing: String?)
        case done(name: String, replaced: Bool)
        case failed(any Error)
    }

    private var importer: PlanImporter {
        PlanImporter(context: model.container.mainContext, library: model.library)
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Shared Plan")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if !isDone {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    }
                }
        }
        .task { read() }
        .errorAlert($error)
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .reading:
            ProgressView("Reading File…")
        case .preview(let file, let days, let existing):
            PlanImportPreview(
                file: file, days: days, existing: existing,
                onAdd: { add(file) }, onReplace: { replace(with: file) })
        case .done(let name, let replaced):
            ContentUnavailableView {
                Label(replaced ? "Plan Updated" : "Plan Added", systemImage: "checkmark.circle")
            } description: {
                Text("“\(name)” is on Home. You’ll find your starting weights as you do each workout the first time.")
            } actions: {
                Button("Go to Home") {
                    model.router.homePath = []
                    model.router.tab = .home
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                Button("Done") { dismiss() }
            }
        case .failed(let error):
            ContentUnavailableView(
                "Can’t Open This Plan", systemImage: "doc.badge.ellipsis", description: Text(error.localizedDescription))
        }
    }

    private var isDone: Bool { if case .done = phase { true } else { false } }

    private func read() {
        guard case .reading = phase else { return }
        do {
            let file = try file.get()
            phase = .preview(file, importer.days(of: file), existing: try importer.existingPlan(for: file)?.name)
        } catch {
            phase = .failed(error)
        }
    }

    private func add(_ file: PlanFile) {
        // A second tap would add the plan twice.
        guard case .preview = phase else { return }
        do {
            let plan = try importer.add(file)
            phase = .done(name: plan.name, replaced: false)
        } catch {
            self.error = error
        }
    }

    private func replace(with file: PlanFile) {
        guard case .preview = phase else { return }
        do {
            // Looked up now: it may have been deleted in another window since the preview appeared.
            guard let plan = try importer.existingPlan(for: file) else { return add(file) }
            do {
                try importer.replace(plan, with: file)
            } catch let failure as SaveError {
                // The plan did change and is saved with the next change, so say both.
                error = failure
            }
            phase = .done(name: plan.name, replaced: true)
        } catch {
            self.error = error
        }
    }
}
