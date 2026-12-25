import ChalkCore
import Foundation
import Observation

/// Shows the phone's active workout and sends the user's changes back.
///
/// Changes appear at once. They wait in `outbox`, saved to disk, until the phone confirms them.
@Observable
final class WatchModel {
    /// The phone's workout with the waiting changes applied. `nil` when there is none.
    private(set) var workout: WorkoutSnapshot?
    private(set) var outbox: WatchOutbox
    /// Set when the user finished or discarded and the phone has not confirmed it yet.
    private(set) var ending: WatchCommand?
    private(set) var selectedSetID: UUID?
    /// Whether changes are stuck. The system can call the phone reachable for a while after it is gone,
    /// so a change without an answer counts too.
    var isWaitingForPhone: Bool { !isPhoneReachable || isPhoneSilent }
    private var isPhoneReachable = false
    private var isPhoneSilent = false
    private(set) var recordingProblem: RecordingProblem?
    /// Changes the phone could not carry out.
    var failureMessage: String?

    let recorder = WorkoutRecorder()

    enum RecordingProblem { case failed, abandoned }

    /// Numbers changed with the crown but not sent yet.
    private var draft: SetDraft?

    @ObservationIgnored private let link = WatchLink()
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var state: WatchState?
    @ObservationIgnored private var recording: WatchRecordingLog
    @ObservationIgnored private let restAlert = RestAlert()
    @ObservationIgnored private var hasLaunched = false
    @ObservationIgnored private var recovery: Task<Void, Never>?
    @ObservationIgnored private var lastActivity = Date.now
    @ObservationIgnored private var draftTask: Task<Void, Never>?
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var isReconciling = false
    @ObservationIgnored private var needsReconcile = false

    private enum Key {
        static let outbox = "outbox"
        static let recording = "recording"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func load<Value: Decodable>(_ key: String) -> Value? {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
        }
        outbox = load(Key.outbox) ?? WatchOutbox()
        recording = load(Key.recording) ?? WatchRecordingLog()
        recorder.onInterruption = { [weak self] in self?.recordingWasInterrupted() }
    }

    // MARK: Life cycle

    func launch() {
        guard !hasLaunched else { return }
        hasLaunched = true
        save()
        Task { [weak self, events = link.events] in
            for await event in events { self?.handle(event) }
        }
        link.activate()
        Task { [weak self] in
            // Checks waiting recordings, and that a session never outlives its workout by much.
            while !Task.isCancelled {
                self?.reconcile()
                try? await Task.sleep(for: .seconds(15))
            }
        }
        #if DEBUG
        WatchDebugScript.runIfAsked(on: self)
        #endif
    }

    func didBecomeActive() {
        lastActivity = .now
        refresh()
        flush()
        reconcile()
    }

    /// Starts the session before the workout itself has arrived.
    func phoneAskedToRecord() {
        launch()
        lastActivity = .now
        Task {
            await recoverOnce()
            try? await recorder.prepare()
            reconcile()
            try? await Task.sleep(for: .seconds(60))
            if recording.recording == nil { recorder.stop() }
        }
    }

    private func handle(_ event: WatchLink.Event) {
        switch event {
        case .received(.state(let new)): receive(new)
        case .received(.commands): break
        case .statusChanged:
            isPhoneReachable = link.isReachable
            flush()
        case .sendFailed: phoneDidNotAnswer()
        }
    }

    /// Internal so the debug script can show a workout without a phone.
    func receive(_ new: WatchState) {
        guard new.revision > state?.revision ?? 0 else { return }
        state = new
        lastActivity = .now
        isPhoneSilent = false
        recording.update(with: new)
        let failures = outbox.acknowledge(new)
        if !failures.isEmpty { failureMessage = Set(failures.map(\.message)).sorted().joined(separator: "\n") }
        save()
        refresh()
        reconcile()
    }

    /// Recalculates what is shown.
    private func refresh() {
        let old = workout
        workout = state?.workout?.applying(outbox.pending)
        ending = workout.flatMap { outbox.ending(of: $0.id) }
        if let end = workout?.rest?.end, end <= .now { workout?.rest = nil }

        if let workout {
            if old?.id != workout.id { recordingProblem = nil }
            // Move on when the selected set was completed on either device, or is gone.
            let selected = selectedSetID.flatMap(workout.set)
            let wasOpen = selectedSetID.flatMap { old?.set($0) }?.isCompleted == false
            if selected == nil || (selected?.isCompleted == true && wasOpen) {
                select(workout.nextSet(after: selected?.id ?? lastCompletedSet(of: workout))
                    ?? selected?.id ?? workout.exercises.last?.sets.last?.id)
            }
        } else {
            select(nil)
        }
        restAlert.update(
            end: ending == nil ? workout?.rest?.end : nil, hasSession: recorder.isRunning
        ) { [weak self] in self?.refresh() }
    }

    private func lastCompletedSet(of workout: WorkoutSnapshot) -> UUID? {
        workout.exercises.flatMap(\.sets).last(where: \.isCompleted)?.id
    }

    // MARK: Sets

    var selection: (exercise: WorkoutSnapshot.Exercise, index: Int)? {
        selectedSetID.flatMap { workout?.location(of: $0) }
    }

    var selectedSet: WorkoutSnapshot.Set? { selection.map { $0.exercise.sets[$0.index] } }

    /// The numbers to show for the selected set.
    var values: WatchSetValues {
        guard let set = selectedSet else { return WatchSetValues() }
        return draft?.values(over: set) ?? set.suggested
    }

    func select(_ id: UUID?) {
        guard id != selectedSetID else { return }
        commitDraft()
        draft = nil
        selectedSetID = id
    }

    /// Moves within the workout in display order.
    func moveSelection(by offset: Int) {
        guard let id = neighbor(offset) else { return }
        select(id)
    }

    func neighbor(_ offset: Int) -> UUID? {
        guard let ids = workout?.exercises.flatMap({ $0.sets.map(\.id) }),
              let index = selectedSetID.flatMap(ids.firstIndex), ids.indices.contains(index + offset)
        else { return nil }
        return ids[index + offset]
    }

    func adjust(_ field: SetField, by clicks: Int) {
        guard let units = workout?.units, let set = selectedSet else { return }
        var new = draft ?? SetDraft(set)
        new.adjust(field, by: clicks, units: units)
        draft = new
        // Send when the crown rests, not for every click.
        draftTask?.cancel()
        draftTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.commitDraft() }
        }
    }

    func commitDraft() {
        draftTask?.cancel()
        guard let draft, let set = selectedSet else { return }
        self.draft = nil
        // Suggestions only become values when the set is completed.
        let change = draft.change
        if change.from != change.to { send(.changeSet(set.id, change)) }
    }

    func toggleCompleted() {
        guard let set = selectedSet else { return }
        let change = draft?.completion(of: set) ?? SetChange(from: set.values, to: set.suggested)
        draftTask?.cancel()
        draft = nil
        send(.completeSet(set.id, change, isCompleted: !set.isCompleted))
    }

    /// The user's changes the phone has not confirmed.
    var waitingChangeCount: Int { outbox.pending.count(where: \.isUserAction) }

    // MARK: Rest and ending

    func startRest() {
        guard let seconds = manualRestSeconds else { return }
        send(.startRest(seconds: seconds))
    }

    var manualRestSeconds: Double? { selection.map(\.exercise.restSeconds).flatMap { $0 > 0 ? $0 : nil } }

    func skipRest() { send(.skipRest) }

    /// Takes the workout easier or goes back. The phone changes the sets, so they follow when it answers.
    func setLighter(_ isLighter: Bool) {
        commitDraft()
        send(.setLighter(isLighter))
    }

    /// Whether the phone still has to answer a `setLighter`.
    var isWaitingForLighter: Bool {
        outbox.pending.contains { command in
            guard command.workoutID == workout?.id, case .setLighter = command.action else { return false }
            return true
        }
    }

    func finish() {
        commitDraft()
        send(.finish)
    }

    func discard() {
        draft = nil
        send(.discard)
    }

    // MARK: Sending

    private func send(_ action: WatchCommand.Action) {
        guard let id = workout?.id else { return }
        lastActivity = .now
        send(action, for: id)
        refresh()
        if ending != nil { reconcile(after: WatchRecordingLog.grace) }
    }

    private func send(_ action: WatchCommand.Action, for workoutID: UUID) {
        outbox.add(action, workoutID: workoutID)
        save()
        flush()
    }

    private func flush() {
        guard !outbox.pending.isEmpty else { return }
        guard link.isReachable else { return queueOutbox() }
        do { try link.sendLive(.commands(outbox.pending)) } catch { queueOutbox() }
        // A live message can get lost without an error if the phone app stops at that moment.
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { self?.phoneDidNotAnswer() }
        }
    }

    private func phoneDidNotAnswer() {
        guard !outbox.pending.isEmpty else { return }
        isPhoneSilent = true
        queueOutbox()
    }

    private func queueOutbox() {
        guard !outbox.pending.isEmpty else { return }
        // Cannot fail: these messages always encode. They also stay in the outbox.
        try? link.queue(.commands(outbox.pending))
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(outbox), forKey: Key.outbox)
        defaults.set(try? JSONEncoder().encode(recording), forKey: Key.recording)
    }

    // MARK: Recording

    private func reconcile(after delay: TimeInterval) {
        Task {
            try? await Task.sleep(for: .seconds(delay))
            reconcile()
        }
    }

    /// Carries out the steps `WatchRecordingLog` asks for, one at a time.
    private func reconcile() {
        needsReconcile = true
        guard !isReconciling else { return }
        isReconciling = true
        Task {
            await recoverOnce()
            while needsReconcile {
                needsReconcile = false
                stopIfAbandoned()
                var failed: [WatchRecordingLog.Step] = []
                while state != nil {
                    // Everything else is read after the answer, because it may have changed meanwhile.
                    let canSave = await recorder.canSave()
                    guard let state, let step = recording.nextStep(
                        state: state, ending: state.workout.flatMap { outbox.ending(of: $0.id) },
                        isRunning: recorder.isCollecting, canSave: canSave, failed: failed, pending: outbox.pending)
                    else { break }
                    if await !perform(step, in: state) { failed.append(step) }
                }
                refresh()
            }
            isReconciling = false
        }
    }

    /// Waits until everything received has been handled, for a background task that has only a short time.
    func finishWork() async {
        var quietChecks = 0
        for _ in 0..<75 where quietChecks < 3 {
            try? await Task.sleep(for: .milliseconds(200))
            let isQuiet = link.isActivated && !link.hasContentPending && !isReconciling
            quietChecks = isQuiet ? quietChecks + 1 : 0
        }
    }

    private func recoverOnce() async {
        let recovery = recovery ?? Task {
            // A session whose workout is unknown cannot be continued.
            if await recorder.recover(), recording.recording == nil { recorder.stop() }
        }
        self.recovery = recovery
        await recovery.value
    }

    /// Returns `false` when the step has to be tried again later.
    private func perform(_ step: WatchRecordingLog.Step, in state: WatchState) async -> Bool {
        defer { save() }
        switch step {
        case .start(let id):
            guard let workout = state.workout, workout.id == id else { return false }
            recording.didStart(id)
            save()
            do {
                try await recorder.start(id, title: workout.title, since: workout.startedAt)
            } catch {
                giveUp(id, because: .failed)
            }
        case .announce(let id):
            recording.didAnnounce(id)
            send(.recordingStarted, for: id)
        case .save(let id, let end):
            do {
                didSave(id, try await recorder.save(endedAt: end))
            } catch {
                await reportSavedOrFailed(id)
            }
        case .recover(let id):
            await reportSavedOrFailed(id)
        case .drop(let id):
            recorder.stop()
            // The phone does not know yet, so it has to write the workout itself.
            if recording.announced == id, state.ending(of: id) == nil { send(.recordingFailed, for: id) }
            recording.didStop(id)
        case .identify(let id):
            guard let sample = try? await recorder.sampleID(for: id) else { return false }
            didSave(id, sample)
        case .settle(let id):
            recording.didSettle(id)
        case .deleteSample(let id):
            do { try await recorder.deleteSample(for: id) } catch { return false }
            recording.didSettle(id)
        case .correct(let correction):
            do {
                let sample = try await recorder.correct(correction)
                send(.sampleCorrected(revision: correction.revision, healthKitID: sample), for: correction.workoutID)
            } catch {
                return false
            }
        }
        return true
    }

    private func didSave(_ id: UUID, _ healthKitID: UUID?) {
        recording.didSave(id, healthKitID: healthKitID)
        if let healthKitID { send(.recordingSaved(healthKitID: healthKitID), for: id) }
    }

    /// After an error or a crash the workout may or may not be in Health. Never report failure if it is.
    private func reportSavedOrFailed(_ id: UUID) async {
        recorder.stop()
        do {
            if let sample = try await recorder.sampleID(for: id) { return didSave(id, sample) }
            send(.recordingFailed, for: id)
            recording.didStop(id)
        } catch {
            // Health cannot be read now, for example because the watch is locked. Look again later.
            recording.didSave(id, healthKitID: nil)
        }
    }

    private func giveUp(_ id: UUID, because problem: RecordingProblem) {
        recorder.stop()
        if recording.announced == id { send(.recordingFailed, for: id) }
        recording.didStop(id)
        recordingProblem = problem
        save()
    }

    private func recordingWasInterrupted() {
        if let id = recording.recording { giveUp(id, because: .failed) }
        refresh()
    }

    private func stopIfAbandoned() {
        guard recorder.isRunning, let id = recording.recording, WatchRecordingLog.isAbandoned(
            lastActivity: lastActivity, isPhoneReachable: link.isReachable) else { return }
        giveUp(id, because: .abandoned)
    }
}
