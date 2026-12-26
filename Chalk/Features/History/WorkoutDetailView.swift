import ChalkCore
import SwiftData
import SwiftUI

/// One finished workout. Push it onto a navigation stack.
struct WorkoutDetailView: View {
    @Environment(WorkoutSessionStore.self) private var session
    @Environment(ExerciseLibrary.self) private var library
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.confirm) private var confirm

    let workout: Workout
    /// Called after the workout was deleted here, for screens that do not close by being dismissed.
    var onDelete: () -> Void = {}

    /// `nil` before the first load and once the workout is gone. The body reads only this, never the model.
    @State private var detail: WorkoutDetail?
    @State private var records: [UUID: [RecordKind]] = [:]
    @State private var revision = 0
    @State private var draft: WorkoutDraft?
    @State private var isSavingAsRoutine = false
    @State private var isShowingMuscles = false
    @State private var isClosed = false
    @State private var failure = ErrorThenAction()

    private let distanceUnit = DistanceUnit.preferred()

    var body: some View {
        List {
            if let detail {
                Section {
                    WorkoutDetailHeader(detail: detail, recordCount: records.count)
                }
                if detail.muscles.plannedSets > 0 {
                    Section {
                        MuscleSummaryCard(summary: detail.muscles, showsProgress: false) { isShowingMuscles = true }
                    }
                }
                Section {
                    Button("Repeat Workout", systemImage: "arrow.clockwise", action: startAgain)
                    Button("Save as Routine", systemImage: "square.and.arrow.down") { isSavingAsRoutine = true }
                }
                ForEach(detail.groups) { group in
                    WorkoutDetailGroup(group: group, records: records, distanceUnit: distanceUnit)
                }
                Section {
                    Button("Delete Workout", systemImage: "trash", role: .destructive, action: requestDelete)
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(detail?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let detail {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    ShareLink(
                        item: detail.shareText(weightUnit: settings.weightUnit, distanceUnit: distanceUnit),
                        subject: Text(detail.title), preview: SharePreview(detail.title))
                    Button("Edit", action: edit)
                }
            }
        }
        .task(id: revision) { await load() }
        .onReceive(
            // Another workout may have changed, and with it which sets here were records.
            NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: RunLoop.main)
        ) { _ in
            revision += 1
        }
        .sheet(item: $draft) { draft in
            FinishedWorkoutEditor(workout: workout, draft: draft) { revision += 1 }
        }
        // Not on the button: a sheet that belongs to a row can lose what is typed in it.
        .sheet(isPresented: $isSavingAsRoutine) { RoutineEditorView(workout: workout) }
        .sheet(isPresented: $isShowingMuscles) {
            if let detail { MuscleSheet(summary: detail.muscles, showsProgress: false) }
        }
        .errorAlert($failure)
    }

    /// Runs whenever the screen appears and after every save while it is visible.
    private func load() async {
        guard !workout.isGone else {
            // While a failed save is being shown, closing waits for the alert.
            if failure.error == nil { close() }
            return
        }
        do {
            detail = WorkoutDetail(workout, library: library)
            records = try await WorkoutRecords.find(in: workout, container: session.context.container)
        } catch is CancellationError {
        } catch {
            failure.error = error
        }
    }

    private func edit() {
        guard !workout.isGone else { return close() }
        draft = WorkoutDraft(
            workout, library: library, weightUnit: settings.weightUnit, distanceUnit: distanceUnit)
    }

    private func startAgain() {
        guard !workout.isGone else { return close() }
        failure.attempt {
            try session.startRepeat(of: workout)
        } then: {
            router.tab = .workout
        }
    }

    private func requestDelete() {
        confirm(
            Text("Delete This Workout?"),
            message: Text("Its sets are removed from your history and records. This can’t be undone."),
            button: "Delete Workout", action: delete)
    }

    private func delete() {
        guard !workout.isGone else { return close() }
        failure.attempt({ try session.delete(workout) }, then: close)
    }

    /// Leaves once only: a second `dismiss` would close the screen below as well.
    private func close() {
        guard !isClosed else { return }
        isClosed = true
        detail = nil
        onDelete()
        dismiss()
    }
}

#Preview(traits: .sampleData) {
    @Previewable @Query(filter: #Predicate<Workout> { $0.endedAt != nil }, sort: \.startedAt, order: .reverse)
    var workouts: [Workout]
    NavigationStack {
        if let workout = workouts.first { WorkoutDetailView(workout: workout) }
    }
}
