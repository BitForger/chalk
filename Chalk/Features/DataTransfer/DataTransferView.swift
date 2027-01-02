import ChalkCore
import SwiftUI
import UniformTypeIdentifiers

/// Import, backup, restore and export. Push it onto the Settings navigation stack.
/// Needs `opensTransferFiles()` on a view around it, which shows the previews.
struct DataTransferView: View {
    @Environment(AppModel.self) private var model
    @Environment(TransferPresenter.self) private var presenter

    @State private var preparing: Export?
    @State private var export: Export?
    @State private var document: TransferDocument?
    @State private var savedFileName: String?
    @State private var isChoosingFile = false
    @State private var copies: [SafetyCopies.Copy] = []
    @State private var hasWorkouts = true
    @State private var error: (any Error)?

    private static let openableTypes: [UTType] = [
        .chalkBackup, .workoutPlan, .chalkPlan, .ironBackup, .commaSeparatedText, .tabSeparatedText, .plainText, .json,
        // Plans written by hand or by other apps. What is inside decides.
        .yaml,
    ]
    // Should another app claim the ending, its files can still be picked.
    + UTType.types(tag: "workoutplan", tagClass: .filenameExtension, conformingTo: nil)

    private enum Export: Equatable {
        case backup, csv

        var type: UTType { self == .backup ? .chalkBackup : .commaSeparatedText }
    }

    var body: some View {
        Form {
            Section {
                exportButton("Save a Backup", systemImage: "externaldrive.badge.plus", .backup)
            } footer: {
                Text("One file with all your workouts, routines, custom exercises, and your exercise and plate settings. Keep it somewhere safe, such as iCloud Drive.")
            }
            Section {
                Button("Choose a File", systemImage: "square.and.arrow.down") { isChoosingFile = true }
            } header: {
                Text("Restore or Import")
            } footer: {
                Text("Open a Chalk or Iron backup, a plan someone sent you, or a CSV file exported from Strong, Hevy or Fitbod. You’ll see what’s inside before anything changes.")
            }
            Section {
                exportButton("Export Sets as CSV", systemImage: "tablecells", .csv)
                    .disabled(!hasWorkouts)
            } header: {
                Text("Spreadsheet")
            } footer: {
                Text(hasWorkouts
                    ? "Every set on its own row, for Numbers or Excel. To move your data to another device, save a backup instead."
                    : "There are no workouts to export yet.")
            }
            if !copies.isEmpty {
                Section {
                    ForEach(copies) { copy in
                        SafetyCopyRow(copy: copy) { presenter.file = ChosenFile(url: copy.url) } onDelete: { delete(copy) }
                    }
                } header: {
                    Text("Automatic Backups")
                } footer: {
                    Text("Chalk saves one of these before it replaces your data, and before it first syncs with iCloud. Tap one to get that data back.")
                }
            }
            if let savedFileName {
                Section { Label("Saved “\(savedFileName)”", systemImage: "checkmark.circle") }
            }
        }
        .navigationTitle("Import & Backup")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(preparing != nil)
        .task(id: presenter.file == nil) { await refresh() }
        .fileExporter(
            isPresented: Binding(get: { document != nil }, set: { if !$0 { document = nil } }),
            document: document, contentType: export?.type ?? .chalkBackup, defaultFilename: ChalkBackup.fileName(for: .now)
        ) { result in
            switch result {
            case .success(let url): savedFileName = url.lastPathComponent
            case .failure(let failure): error = failure
            }
        }
        .fileImporter(
            isPresented: $isChoosingFile,
            allowedContentTypes: Self.openableTypes
        ) { result in
            switch result {
            case .success(let url): presenter.file = ChosenFile(url: url)
            case .failure(let failure): error = failure
            }
        }
        .errorAlert($error)
    }

    private func exportButton(_ title: LocalizedStringKey, systemImage: String, _ kind: Export) -> some View {
        Button {
            Task { await prepare(kind) }
        } label: {
            HStack {
                Label(title, systemImage: systemImage)
                if preparing == kind {
                    Spacer()
                    ProgressView()
                }
            }
        }
    }

    private func prepare(_ kind: Export) async {
        savedFileName = nil
        preparing = kind
        defer { preparing = nil }
        do {
            // The file is written from what is stored, so a change still waiting to be saved has to go first.
            try model.session.saveIfNeeded()
            let store = TransferStore(container: model.container, plateSettings: model.plates.record)
            let data = try await kind == .backup ? store.backupData() : store.csvData()
            export = kind
            document = TransferDocument(data: data)
        } catch {
            self.error = error
        }
    }

    private func refresh() async {
        do {
            copies = try SafetyCopies().all()
            hasWorkouts = try await TransferStore(container: model.container).workoutCount() > 0
        } catch {
            self.error = error
        }
    }

    private func delete(_ copy: SafetyCopies.Copy) {
        do {
            try SafetyCopies().delete(copy)
            copies.removeAll { $0 == copy }
        } catch {
            self.error = error
        }
    }
}

private struct SafetyCopyRow: View {
    let copy: SafetyCopies.Copy
    let onOpen: () -> Void
    let onDelete: () -> Void

    @Environment(\.confirm) private var confirm

    var body: some View {
        Button(action: onOpen) {
            LabeledContent {
                Text(Int64(copy.byteCount), format: .byteCount(style: .file))
            } label: {
                Text(copy.createdAt, format: .dateTime.day().month().year().hour().minute())
                    .foregroundStyle(Color.primary)
            }
        }
        .swipeActions {
            Button("Delete", systemImage: "trash", action: requestDelete).tint(.red)
            ShareLink(item: copy.url)
        }
        .contextMenu {
            ShareLink(item: copy.url)
            Button("Delete", systemImage: "trash", role: .destructive, action: requestDelete)
        }
    }

    private func requestDelete() {
        confirm(
            Text("Delete this backup?"),
            message: Text("The data in it can’t be brought back. What’s in Chalk now is not affected."),
            button: "Delete Backup", action: onDelete)
    }
}

#Preview(traits: .sampleData) {
    NavigationStack { DataTransferView() }.opensTransferFiles()
}
