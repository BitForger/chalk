#if DEBUG
import ChalkCore
import HealthKit
import SwiftData
import SwiftUI

/// Finishes, edits and deletes real workouts and lists what Health holds afterwards.
/// Open it with the launch arguments `-skip-onboarding -health-debug`.
struct HealthDebugView: View {
    let health: HealthService
    @Environment(WorkoutSessionStore.self) private var session
    @Query(sort: \Workout.startedAt, order: .reverse) private var workouts: [Workout]
    @State private var samples: [HKWorkout] = []
    @State private var bodyWeight: Double?
    @State private var isConfirmingDelete = false
    @State private var error: (any Error)?

    static func presentIfRequested(health: HealthService, session: WorkoutSessionStore, settings: AppSettings) {
        guard ProcessInfo.processInfo.arguments.contains("-health-debug"),
            let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
            let root = scene.keyWindow?.rootViewController, root.presentedViewController == nil
        else { return }
        let host = UIHostingController(
            rootView: HealthDebugView(health: health)
                .environment(session).environment(settings).modelContainer(session.context.container))
        host.modalPresentationStyle = .fullScreen
        root.present(host, animated: false)
    }

    var body: some View {
        NavigationStack {
            List {
                NavigationLink("Health Settings") { HealthSettingsContent(health: health) }
                Section("Newest: \(workouts.first?.title ?? "none"), \(workouts.count) in Chalk") {
                    Button("Finish a Workout") { run(finish) }
                    Button("Rename Newest") { run { try session.edit(newest()) { $0.title += " edited" } } }
                    Button("Edit a Set of Newest") {
                        run { try session.edit(newest()) { $0.completedSets.first?.reps = 9 } }
                    }
                    Button("Delete Newest") { isConfirmingDelete = true }
                        .confirmationDialog("Delete the newest workout?", isPresented: $isConfirmingDelete) {
                            Button("Delete Workout", role: .destructive) { run { try session.delete(newest()) } }
                        }
                    Button("Finish, Rename and Delete") {
                        run {
                            try finish()
                            try session.edit(newest()) { $0.title += " edited" }
                            try session.delete(newest())
                        }
                    }
                }
                Section("Chalk Samples in Health: \(samples.count)") {
                    ForEach(samples, id: \.uuid) { sample in
                        VStack(alignment: .leading) {
                            Text(sample.metadata?[HKMetadataKeyWorkoutBrandName] as? String ?? "No title")
                            Text("\(sample.uuid.uuidString.suffix(8)) v\(String(describing: sample.metadata?[HKMetadataKeySyncVersion] ?? 0)) \(Int(sample.duration)) s, matches Chalk: \(workouts.contains { $0.healthKitID == sample.uuid } ? "yes" : "no")")
                                .font(.caption)
                        }
                    }
                }
                Section("Body Weight") {
                    Text(bodyWeight.map { "\($0.formatted()) kg" } ?? "None")
                }
            }
            .navigationTitle("Health Debug")
            .task { await reload() }
            .toolbar { Button("Reload") { Task { await reload() } } }
            .errorAlert($error)
        }
    }

    private struct NoWorkout: Error {}

    private func newest() throws -> Workout {
        let descriptor = FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        guard let workout = try session.context.fetch(descriptor).first else { throw NoWorkout() }
        return workout
    }

    private func finish() throws {
        let workout = try session.startEmpty(title: "Debug", at: .now.addingTimeInterval(-1_800))
        guard let squat = ExerciseCatalog.bundled["Barbell_Squat"] else { throw NoWorkout() }
        let exercise = try session.addExercise(squat, to: workout)
        if let set = exercise.orderedSets.first { try session.setCompleted(true, set) }
        try session.finish()
    }

    private func run(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error }
        Task { await reload() }
    }

    private func reload() async {
        await health.finishWork()
        do {
            bodyWeight = try await health.latestBodyWeight()
            health.refresh()
            guard health.access != .notDetermined else { return }
            samples = try await HKSampleQueryDescriptor(
                predicates: [.workout(HKQuery.predicateForObjects(from: .default()))],
                sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)]
            ).result(for: HKHealthStore())
        } catch {
            self.error = error
        }
    }
}
#endif
