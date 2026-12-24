import Foundation
import Testing
@testable import ChalkCore

@Suite struct HealthHandoffTests {
    let sample = UUID()

    private func decide(
        _ event: HealthHandoff.Event, active: Bool, _ recorder: HealthRecorder, stored: UUID? = nil, saves: Bool = true
    ) -> HealthHandoff.Decision {
        HealthHandoff.decide(event, isActive: active, recorder: recorder, healthKitID: stored, savesToHealth: saves)
    }

    @Test func watchTakesOverOnlyDuringTheWorkout() {
        #expect(decide(.started, active: true, .phone) == .giveToWatch)
        #expect(decide(.started, active: true, .phone, saves: false) == .nothing)
        #expect(decide(.started, active: false, .phone) == .nothing)
    }

    @Test func storesTheWatchSample() {
        #expect(decide(.saved(sample), active: false, .watch) == .store(sample))
        #expect(decide(.saved(sample), active: false, .watch, stored: sample) == .nothing)
        #expect(decide(.saved(sample), active: true, .watch) == .takeBack)
    }

    @Test func phoneTakesOverWhenTheWatchFails() {
        #expect(decide(.failed, active: true, .watch) == .takeBack)
        #expect(decide(.failed, active: false, .watch) == .takeBackAndExport)
        #expect(decide(.timedOut, active: false, .watch) == .takeBackAndExport)
    }

    @Test func neverWritesTwice() {
        for event in [HealthHandoff.Event.failed, .timedOut, .saved(UUID()), .started] {
            #expect(decide(event, active: false, .phone) == .nothing)
            #expect(decide(event, active: false, .phone, stored: sample) == .nothing)
            #expect(decide(event, active: false, .watch, stored: sample) == .nothing)
        }
    }
}

@Suite struct RecordingLogTests {
    let id = UUID()
    let sample = UUID()
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func state(
        active: Bool = true, _ result: WorkoutEnding.Result? = nil, recorder: HealthRecorder = .phone, saves: Bool = true
    ) -> WatchState {
        let workout = WorkoutSnapshot(
            id: id, title: "", startedAt: now, units: .init(weight: .kilograms, usesMiles: false),
            savesToHealth: saves, recorder: recorder, exercises: [])
        return WatchState(
            revision: 1, workout: active ? workout : nil,
            endings: result.map { [WorkoutEnding(workoutID: id, result: $0)] } ?? [])
    }

    private func next(
        _ log: WatchRecordingLog, _ state: WatchState, ending: WatchCommand? = nil, running: Bool = true,
        canSave: Bool = true, after seconds: Double = 0
    ) -> WatchRecordingLog.Step? {
        log.nextStep(
            state: state, ending: ending, isRunning: running, canSave: canSave, now: now.addingTimeInterval(seconds))
    }

    private var recording: WatchRecordingLog {
        var log = WatchRecordingLog()
        log.didStart(id)
        log.didAnnounce(id)
        return log
    }

    @Test func recordsAndSaves() {
        var log = WatchRecordingLog()
        #expect(next(log, state(), running: false) == .start(id))
        log.didStart(id)
        #expect(next(log, state()) == .announce(id))
        log.didAnnounce(id)
        #expect(next(log, state(recorder: .watch)) == nil)
        let finished = state(active: false, .finished(at: now, recorder: .watch, healthKitID: nil))
        #expect(next(log, finished) == .save(id, endedAt: now))
        log.didSave(id, healthKitID: sample)
        #expect(next(log, finished, running: false) == nil)
        let stored = state(active: false, .finished(at: now, recorder: .watch, healthKitID: sample))
        #expect(next(log, stored, running: false) == .settle(id))
        log.didSettle(id)
        #expect(next(log, stored, running: false) == nil)
    }

    @Test func neverAnnouncesWhatItCannotSave() {
        var log = WatchRecordingLog()
        log.didStart(id)
        #expect(next(log, state(), canSave: false) == nil)
        #expect(next(log, state(saves: false)) == nil)
    }

    @Test func announcesAgainAfterSavingWasSwitchedOffAndOn() {
        var log = recording
        log.update(with: state(saves: false))
        #expect(next(log, state()) == .announce(id))
    }

    @Test func dropsWhenThePhoneSavesOrDiscards() {
        #expect(next(recording, state(active: false, .discarded)) == .drop(id))
        #expect(next(recording, state(active: false, .finished(at: now, recorder: .phone, healthKitID: nil))) == .drop(id))
        #expect(next(recording, state(active: false)) == .drop(id))
    }

    @Test func deletesALateSample() {
        var log = recording
        log.didSave(id, healthKitID: sample)
        for result in [WorkoutEnding.Result.discarded, .finished(at: now, recorder: .phone, healthKitID: UUID()),
                       .finished(at: now, recorder: .watch, healthKitID: UUID())] {
            #expect(next(log, state(active: false, result), running: false) == .deleteSample(id))
        }
        // The phone refused the finish and goes on alone. The watch must not start over.
        #expect(next(log, state(), running: false) == nil)
    }

    @Test func endsWithoutThePhone() {
        var outbox = WatchOutbox()
        let finish = outbox.add(.finish, workoutID: id, at: now)
        #expect(next(recording, state(recorder: .watch), ending: finish, after: 5) == nil)
        #expect(next(recording, state(recorder: .watch), ending: finish, after: 20) == .save(id, endedAt: now))
        #expect(next(recording, state(), ending: finish, running: false, after: 20) == .recover(id))
        let discard = outbox.add(.discard, workoutID: id, at: now)
        #expect(next(recording, state(recorder: .watch), ending: discard, after: 20) == .drop(id))
        // Not started yet and already finishing: do not start.
        #expect(next(WatchRecordingLog(), state(), ending: finish, running: false) == nil)
    }

    @Test func recoversAfterACrash() {
        #expect(next(recording, state(recorder: .watch), running: false) == .start(id))
        let finished = state(active: false, .finished(at: now, recorder: .watch, healthKitID: nil))
        #expect(next(recording, finished, running: false) == .recover(id))
    }

    @Test func correctsASampleOnceItIsSettled() {
        var phone = PhoneSyncLog()
        phone.correct(id, .times(start: now, end: now))
        phone.correct(id, .deleted)
        #expect(phone.corrections.map(\.content) == [.deleted])
        let correction = phone.corrections[0]
        var state = state(active: false, .finished(at: now, recorder: .watch, healthKitID: sample))
        state.corrections = [correction]

        var log = recording
        log.didSave(id, healthKitID: sample)
        #expect(next(log, state, running: false) == .settle(id))
        log.didSettle(id)
        #expect(next(log, state, running: false) == .correct(correction))

        var outbox = WatchOutbox()
        outbox.add(.sampleCorrected(revision: correction.revision, healthKitID: nil), workoutID: id)
        #expect(log.nextStep(
            state: state, ending: nil, isRunning: false, canSave: true, pending: outbox.pending) == nil)

        phone.markCorrected(id, revision: correction.revision - 1)
        #expect(phone.corrections == [correction], "an older answer does not count")
        phone.markCorrected(id, revision: correction.revision)
        #expect(phone.corrections.isEmpty)
    }

    @Test func aFailedStepDoesNotBlockOthers() {
        var log = recording
        log.didSave(id, healthKitID: sample)
        var state = state(active: false, .discarded)
        let other = SampleCorrection(workoutID: UUID(), revision: 1, content: .deleted)
        state.corrections = [other]
        #expect(next(log, state, running: false) == .deleteSample(id))
        #expect(log.nextStep(
            state: state, ending: nil, isRunning: false, canSave: true, failed: [.deleteSample(id)]) == .correct(other))
    }

    @Test func givesUpWhenAbandoned() {
        func abandoned(hours: Double, reachable: Bool) -> Bool {
            WatchRecordingLog.isAbandoned(
                lastActivity: now, isPhoneReachable: reachable, now: now.addingTimeInterval(hours * 3600))
        }
        #expect(!abandoned(hours: 0.9, reachable: false))
        #expect(abandoned(hours: 1.1, reachable: false))
        #expect(!abandoned(hours: 5, reachable: true))
        #expect(abandoned(hours: 6.1, reachable: true))
    }
}
