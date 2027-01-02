import ChalkCore
import Observation
import SwiftUI

struct ChosenFile: Identifiable {
    let id = UUID()
    /// Where the file is, or a `PlanLink` that holds it.
    let url: URL
}

/// Shows the preview for a file from anywhere in the app.
@Observable
final class TransferPresenter {
    var file: ChosenFile?
}

/// Whether all data is being swapped right now. Shared, because every iPad window has to let go of the old data.
@Observable
private final class Replacement {
    static let shared = Replacement()
    var isRunning = false
}

extension View {
    /// Shows the plan or import preview for files opened here, from Files, another app or a `PlanLink`. Put it on the
    /// tabs.
    ///
    /// It also takes the tabs away while a backup replaces all data. A screen that still held a deleted
    /// workout would crash as soon as it read the sets. The tabs come back new, at their first screens.
    func opensTransferFiles() -> some View { modifier(OpensTransferFiles()) }
}

private struct OpensTransferFiles: ViewModifier {
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    #if DEBUG
    @Environment(AppModel.self) private var model
    #endif
    @State private var presenter = TransferPresenter()

    func body(content: Content) -> some View {
        ZStack {
            if Replacement.shared.isRunning {
                Color(.systemBackground).ignoresSafeArea()
            } else {
                content
            }
        }
        .environment(presenter)
        .onOpenURL { url in
            if url.isFileURL || PlanLink.file(in: url) != nil { presenter.file = ChosenFile(url: url) }
        }
        .sheet(item: Binding(get: { canOpen ? presenter.file : nil }, set: { presenter.file = $0 })) {
            OpenedFileSheet(file: $0).confirmationHost()
        }
        // Files are chosen in Settings, which has to make room for the preview.
        .onChange(of: presenter.file?.id) { if presenter.file != nil { router.isSettingsOpen = false } }
        .onChange(of: Replacement.shared.isRunning) { if Replacement.shared.isRunning { router.reset() } }
        #if DEBUG
        .task { PlanSample.open(in: model, with: presenter) }
        #endif
    }
}

private extension OpensTransferFiles {
    /// A file opened before onboarding is finished waits for it.
    var canOpen: Bool { settings.hasFinishedOnboarding && !router.isSettingsOnScreen }
}

/// Reads a file, shows what is in it, and restores or imports it once the user agrees.
struct TransferSheet: View {
    let file: ChosenFile

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var phase = Phase.reading
    @State private var data: Data?
    @State private var weightUnit: WeightUnit?
    @State private var distanceUnit: DistanceUnit?
    @State private var error: (any Error)?

    private enum Phase {
        case reading
        case backup(ChalkBackup, currentWorkouts: Int)
        /// With the units the file was read with.
        case history(ImportedHistory, ImportPlan, Units)
        case working
        /// `replaced` when all earlier data was swapped for the file's. `lacksRoutines` when workouts were imported
        /// that Chalk could not make routines from.
        case done(RestoreResult, replaced: Bool, lacksRoutines: Bool)
        case failed(any Error)
    }

    private struct Units: Equatable {
        let weight: WeightUnit?
        let distance: DistanceUnit?
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if canCancel {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    }
                }
        }
        .interactiveDismissDisabled(isWorking)
        .task(id: units) { await read(units) }
        .errorAlert($error)
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .reading:
            ProgressView("Reading File…")
        case .backup(let backup, let currentWorkouts):
            RestorePreview(
                backup: backup, currentWorkouts: currentWorkouts,
                reachesOtherDevices: model.sync.reachesOtherDevices
            ) { mode in
                Task {
                    await run(returningTo: phase, replaces: mode == .replace) { store in
                        let result = try await store.restore(
                            backup, mode: mode, ownWorkoutID: model.session.active?.id,
                            stampsDates: model.settings.hasStampedDates)
                        model.plates.restore(backup.plateSettings, mode: mode)
                        return result
                    }
                }
            }
        case .history(let history, let plan, let readUnits):
            ImportPreview(
                history: history, plan: plan, isReading: readUnits != units, weightUnit: $weightUnit, distanceUnit: $distanceUnit
            ) { choices, routines in
                var history = history
                history.routines += routines
                let lacksRoutines = !plan.newWorkouts.isEmpty && plan.knownWorkouts == 0
                    && plan.suggestedRoutines.isEmpty && history.routines.isEmpty
                Task {
                    await run(returningTo: phase, lacksRoutines: lacksRoutines) { [history] in
                        try await $0.add(history, choices: choices)
                    }
                }
            }
        case .working:
            VStack(spacing: 12) {
                ProgressView().controlSize(.large)
                Text("Saving…").font(.headline)
                Text("A long history can take a minute. Keep Chalk open.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
            .accessibilityElement(children: .combine)
        case .done(let result, let replaced, let lacksRoutines):
            TransferDoneView(result: result, replaced: replaced, lacksRoutines: lacksRoutines) { dismiss() }
        case .failed(let error):
            ContentUnavailableView(
                "Can’t Open This File", systemImage: "doc.badge.ellipsis", description: Text(error.localizedDescription))
        }
    }

    private var title: LocalizedStringKey {
        switch phase {
        case .backup: "Restore Backup"
        case .history(let history, _, _): "Import from \(history.source.name)"
        default: "Import & Backup"
        }
    }

    private var isWorking: Bool { if case .working = phase { true } else { false } }

    private var canCancel: Bool {
        switch phase {
        case .working, .done: false
        default: true
        }
    }

    private var units: Units { Units(weight: weightUnit, distance: distanceUnit) }

    private func read(_ units: Units) async {
        switch phase {
        case .reading: break
        case .history(_, _, let readUnits) where readUnits != units: break
        default: return
        }
        do {
            let store = TransferStore(container: model.container)
            let data = if let data { data } else { try await TransferFileLoader.data(at: file.url) }
            self.data = data
            let next: Phase
            switch try await TransferFileLoader.read(data, weightUnit: units.weight, distanceUnit: units.distance) {
            case .backup(let backup):
                next = .backup(backup, currentWorkouts: try await store.workoutCount())
            case .history(let history):
                next = .history(history, try await store.plan(history), units)
            }
            // A newer unit choice has started another read.
            if !Task.isCancelled { phase = next }
        } catch {
            if !Task.isCancelled { phase = .failed(error) }
        }
    }

    private func run(
        returningTo preview: Phase, replaces: Bool = false, lacksRoutines: Bool = false,
        _ action: @escaping (TransferStore) async throws -> RestoreResult
    ) async {
        phase = .working
        if replaces {
            Replacement.shared.isRunning = true
            model.sync.isReplacingData = true
        }
        defer {
            if replaces {
                Replacement.shared.isRunning = false
                model.sync.isReplacingData = false
            }
        }
        let restoredWorkoutID: UUID?
        do {
            // A change that could not be saved earlier would be missed now and written over the result later.
            try model.session.saveIfNeeded()
            // Lets SwiftUI take the tabs down before anything they show is deleted.
            if replaces { try await Task.sleep(for: .milliseconds(300)) }
            let result = try await action(
                TransferStore(container: model.container, plateSettings: model.plates.record))
            phase = .done(result, replaced: replaces, lacksRoutines: lacksRoutines)
            restoredWorkoutID = result.activeWorkoutID
        } catch {
            // Nothing was changed, so the user can try again.
            phase = preview
            self.error = error
            return
        }
        do {
            try model.session.reload(adopting: restoredWorkoutID)
            try model.library.reload()
        } catch {
            self.error = error
        }
        model.sharing.sync()
    }
}

private struct TransferDoneView: View {
    let result: RestoreResult
    let replaced: Bool
    let lacksRoutines: Bool
    let onDone: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(added.isEmpty && !replaced ? "Nothing New" : "All Done", systemImage: "checkmark.circle")
        } description: {
            if replaced {
                Text(result.savedSafetyCopy
                    ? "Chalk now matches this backup. Your earlier data is under Automatic Backups."
                    : "Chalk now matches this backup.")
            } else if added.isEmpty {
                Text("Everything in this file was already in Chalk.")
            } else {
                // A stack, because iOS 27 puts no space between the texts of a description.
                VStack(spacing: 12) {
                    Text("Added \(added.formatted(.list(type: .and))).")
                    if result.knownWorkouts > 0 {
                        Text("Already in Chalk and unchanged: \(Self.count("^[\(result.knownWorkouts) workout](inflect: true)")).")
                    }
                    if lacksRoutines {
                        Text("Chalk could not find routines in your workouts. Do you want to make some from the ones you liked?")
                    }
                }
            }
        } actions: {
            if lacksRoutines {
                NavigationLink("Make Routines") { RoutinesFromWorkoutsView(onDone: onDone) }
                    .buttonStyle(.borderedProminent)
                Button("Not Now", action: onDone)
            } else {
                Button("Done", action: onDone).buttonStyle(.borderedProminent)
            }
        }
    }

    private var added: [String] {
        var parts: [String] = []
        if result.addedWorkouts > 0 { parts.append(Self.count("^[\(result.addedWorkouts) workout](inflect: true)")) }
        if result.addedRoutines > 0 { parts.append(Self.count("^[\(result.addedRoutines) routine](inflect: true)")) }
        if result.addedExercises > 0 { parts.append(Self.count("^[\(result.addedExercises) custom exercise](inflect: true)")) }
        return parts
    }

    private static func count(_ text: String.LocalizationValue) -> String {
        String(AttributedString(localized: text).characters)
    }
}
