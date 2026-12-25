import Foundation
import Testing
@testable import ChalkCore

private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
private let kilograms = DisplayUnits(weight: .kilograms, usesMiles: false)

private func snapshot(
    sets: Int = 3, exercises: Int = 1, superset: Bool = false, rest: Double = 90,
    recorder: HealthRecorder = .phone, savesToHealth: Bool = true
) -> WorkoutSnapshot {
    let group = superset ? UUID() : nil
    return WorkoutSnapshot(
        id: UUID(), title: "A", startedAt: start, units: kilograms, savesToHealth: savesToHealth, recorder: recorder,
        exercises: (0..<exercises).map { index in
            .init(
                id: UUID(), name: "Exercise \(index)", tracking: .weightAndReps, supersetID: group, restSeconds: rest,
                sets: (0..<sets).map { _ in .init(id: UUID(), values: WatchSetValues(weightKilograms: 60, reps: 5)) })
        })
}

@Suite struct WatchMessageTests {
    @Test func survivesEncoding() throws {
        var workout = snapshot(exercises: 2, superset: true)
        workout.exercises[0].sets[0].values.weightKilograms = WeightUnit.pounds.kilograms(from: 137.5)
        workout.rest = .init(end: start.addingTimeInterval(1.234567), duration: 90)
        let state = WatchMessage.state(WatchState(
            revision: 7, workout: workout,
            endings: [
                .init(workoutID: UUID(), result: .discarded),
                .init(workoutID: UUID(), result: .finished(at: start, recorder: .watch, healthKitID: UUID())),
            ],
            applied: [UUID(): 4], failures: [.init(id: .init(source: UUID(), sequence: 3), message: "No")]))
        #expect(WatchMessage(data: try state.encoded()) == state)

        var outbox = WatchOutbox()
        outbox.add(.completeSet(UUID(), .init(from: .init(), to: .init(reps: 5)), isCompleted: true), workoutID: UUID())
        outbox.add(.recordingSaved(healthKitID: UUID()), workoutID: UUID())
        let commands = WatchMessage.commands(outbox.pending)
        #expect(WatchMessage(data: try commands.encoded()) == commands)
    }

    @Test(arguments: [
        #"{"version":2,"message":{"commands":{"_0":[]}}}"#, #"{"version":1,"message":{"dance":{}}}"#, "nonsense", "",
    ])
    func ignoresWhatItDoesNotKnow(json: String) {
        #expect(WatchMessage(data: Data(json.utf8)) == nil)
    }
}

@Suite struct SetValuesTests {
    let seen = WatchSetValues(weightKilograms: 60, reps: 5)

    @Test func appliesOnlyEditedFields() {
        let change = SetChange(from: seen, to: WatchSetValues(weightKilograms: 62.5, reps: 5))
        #expect(change.applied(to: seen).weightKilograms == 62.5)
        // The phone changed the reps meanwhile, and the watch did not touch them.
        #expect(change.applied(to: .init(weightKilograms: 60, reps: 8)) == .init(weightKilograms: 62.5, reps: 8))
        // The phone changed the weight meanwhile, so its value stays.
        #expect(change.applied(to: .init(weightKilograms: 70, reps: 5)).weightKilograms == 70)
        let once = change.applied(to: seen)
        #expect(change.applied(to: once) == once)
    }

    @Test(arguments: [(61.25, 1, 61.5), (61.25, -1, 61), (60, 3, 61.5), (0.5, -4, 0)])
    func weightLandsOnRoundValues(value: Double, clicks: Int, expected: Double) {
        var values = WatchSetValues(weightKilograms: value)
        values.adjust(.weight, by: clicks, units: kilograms)
        #expect(values.weightKilograms == expected)
    }

    @Test func adjustsPoundsWithoutDrift() {
        var values = WatchSetValues(weightKilograms: WeightUnit.pounds.kilograms(from: 135))
        for clicks in [5, -3, 3] { values.adjust(.weight, by: clicks, units: .init(weight: .pounds, usesMiles: true)) }
        #expect(WeightUnit.pounds.number(fromKilograms: values.weightKilograms!) == "140")
    }

    @Test func aDraftNeverOverwritesThePhone() {
        let seen = WorkoutSnapshot.Set(id: UUID(), values: .init(weightKilograms: 80), previous: .init(reps: 5))
        var draft = SetDraft(seen)
        draft.adjust(.weight, by: 5, units: kilograms)
        #expect(draft.change == SetChange(from: .init(weightKilograms: 80), to: .init(weightKilograms: 82.5)))
        #expect(draft.completion(of: seen).to == .init(weightKilograms: 82.5, reps: 5))

        // The phone logs the set before the draft is sent.
        var logged = seen
        logged.values = .init(weightKilograms: 85, reps: 6)
        logged.isCompleted = true
        #expect(draft.values(over: logged) == .init(weightKilograms: 82.5, reps: 6))
        #expect(draft.change.applied(to: logged.values) == logged.values)
        #expect(draft.completion(of: logged).applied(to: logged.values) == logged.values)
    }

    @Test func suggestsLastTimeThenTarget() {
        var set = WorkoutSnapshot.Set(id: UUID(), previous: .init(weightKilograms: 50, reps: 6), targetRepsLower: 8)
        #expect(set.suggested == .init(weightKilograms: 50, reps: 6))
        set.values.weightKilograms = 55
        #expect(set.suggested == .init(weightKilograms: 55, reps: 6))
        set.previous = nil
        #expect(set.suggested == .init(weightKilograms: 55, reps: 8))
        set.values.reps = 6
        set.isCompleted = true
        #expect(set.suggested == .init(weightKilograms: 55, reps: 6))
    }

    @Test func matchesWarmUpsWithWarmUps() {
        let last: [(SetKind, WatchSetValues)] = [(.warmUp, .init(reps: 10)), (.working, .init(reps: 5)), (.failure, .init(reps: 4))]
        #expect(WorkoutSnapshot.match([.working, .warmUp, .working, .working], with: last).map { $0?.reps } == [5, 10, 4, nil])
    }
}

@Suite struct CommandTests {
    @Test func handlesEachCommandOnceInAnyOrder() {
        var outbox = WatchOutbox()
        let workout = UUID()
        let commands = (0..<4).map { _ in outbox.add(.skipRest, workoutID: workout) }
        var log = PhoneSyncLog()
        var handled: [Int] = []
        // A later, longer batch overtakes an earlier one, and both arrive twice.
        for batch in [Array(commands[0..<3].reversed()), Array(commands[0..<1]), commands + commands, commands] {
            for command in log.unhandled(batch) {
                handled.append(command.id.sequence)
                log.markHandled(command.id)
            }
        }
        #expect(handled == [1, 2, 3, 4])
    }

    @Test func numbersEachWatchSeparately() {
        var (first, second) = (WatchOutbox(), WatchOutbox())
        var log = PhoneSyncLog()
        for _ in 0..<3 { log.markHandled(first.add(.skipRest, workoutID: UUID()).id) }
        #expect(log.unhandled([second.add(.skipRest, workoutID: UUID())]).count == 1)
    }

    @Test func keepsCommandsUntilConfirmed() {
        var outbox = WatchOutbox()
        let id = UUID()
        outbox.add(.skipRest, workoutID: id)
        let failed = outbox.add(.finish, workoutID: id)
        let last = outbox.add(.recordingStarted, workoutID: id)
        #expect(outbox.acknowledge(WatchState(revision: 1)).isEmpty)
        #expect(outbox.pending.count == 3)
        #expect(outbox.ending(of: id) == failed)

        let failure = CommandFailure(id: failed.id, message: "No")
        let state = WatchState(revision: 2, applied: [outbox.source: 2], failures: [failure])
        #expect(outbox.acknowledge(state) == [failure])
        #expect(outbox.pending == [last])
        #expect(outbox.acknowledge(state).isEmpty, "a failure is reported once")
    }

    @Test func revisionsAlwaysGrow() {
        var log = PhoneSyncLog()
        let first = log.nextRevision(at: start)
        #expect(log.nextRevision(at: start.addingTimeInterval(-3600)) > first)
        var reinstalled = PhoneSyncLog()
        #expect(reinstalled.nextRevision(at: start.addingTimeInterval(1)) > first)
    }

    @Test func showsPendingCommands() {
        let workout = snapshot()
        let set = workout.exercises[0].sets[0]
        var outbox = WatchOutbox()
        outbox.add(
            .completeSet(set.id, .init(from: set.values, to: .init(weightKilograms: 65, reps: 5)), isCompleted: true),
            workoutID: workout.id, at: start)
        outbox.add(.finish, workoutID: UUID())
        let shown = workout.applying(outbox.pending)
        #expect(shown.set(set.id)?.isCompleted == true)
        #expect(shown.set(set.id)?.values.weightKilograms == 65)
        #expect(shown.rest == .init(end: start.addingTimeInterval(90), duration: 90))
        outbox.add(.skipRest, workoutID: workout.id)
        #expect(workout.applying(outbox.pending).rest == nil)
    }
}

@Suite struct NavigationTests {
    private func walk(_ workout: WorkoutSnapshot) -> [String] {
        var workout = workout
        var order: [String] = []
        var current = workout.nextSet(after: nil)
        while let id = current, let (exercise, index) = workout.location(of: id), order.count < 50 {
            order.append("\(exercise.name.suffix(1))\(index)")
            let position = workout.exercises.firstIndex { $0.id == exercise.id }!
            workout.exercises[position].sets[index].isCompleted = true
            current = workout.nextSet(after: id)
        }
        return order
    }

    @Test func goesThroughExercisesInOrder() {
        #expect(walk(snapshot(sets: 2, exercises: 2)) == ["00", "01", "10", "11"])
    }

    @Test func alternatesInSupersets() {
        #expect(walk(snapshot(sets: 2, exercises: 3, superset: true)) == ["00", "10", "20", "01", "11", "21"])
    }

    @Test func returnsToSkippedSets() {
        let workout = snapshot(sets: 2, exercises: 2)
        #expect(workout.nextSet(after: workout.exercises[1].sets[1].id) == workout.exercises[1].sets[0].id)
    }
}
