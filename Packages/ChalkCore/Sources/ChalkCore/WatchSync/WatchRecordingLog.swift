import Foundation

/// What the watch remembers about its Health recordings, and the logic that decides what to do next.
/// Save it after every change.
public struct WatchRecordingLog: Codable, Equatable, Sendable {
    public struct Sample: Codable, Equatable, Sendable {
        public var workoutID: UUID
        /// `nil` when Health saved the workout but could not say which one it is, for example while locked.
        public var healthKitID: UUID?

        public init(workoutID: UUID, healthKitID: UUID?) {
            self.workoutID = workoutID
            self.healthKitID = healthKitID
        }
    }

    public enum Step: Equatable, Sendable {
        case start(UUID)
        /// Tell the phone that the watch will save this workout.
        case announce(UUID)
        case save(UUID, endedAt: Date)
        case drop(UUID)
        /// The recording was lost in a crash. Look for a saved sample, otherwise report failure.
        case recover(UUID)
        case identify(UUID)
        /// The phone has stored the sample's ID.
        case settle(UUID)
        case deleteSample(UUID)
        case correct(SampleCorrection)
    }

    /// The workout being recorded. Stays set after a crash.
    public private(set) var recording: UUID?
    public private(set) var announced: UUID?
    /// Workouts whose recording is over. They are never recorded again.
    public private(set) var closed: [UUID] = []
    /// Samples written to Health that the phone has not settled yet.
    public private(set) var samples: [Sample] = []

    /// How long the phone gets to answer a finish before the watch saves by itself.
    public static let grace: TimeInterval = 20

    public init() {}

    public mutating func didStart(_ id: UUID) { recording = id }
    public mutating func didAnnounce(_ id: UUID) { announced = id }

    public mutating func didStop(_ id: UUID) {
        if recording == id { recording = nil }
        if announced == id { announced = nil }
        closed = (closed.filter { $0 != id } + [id]).suffix(10)
    }

    public mutating func didSave(_ id: UUID, healthKitID: UUID?) {
        samples.removeAll { $0.workoutID == id }
        samples.append(Sample(workoutID: id, healthKitID: healthKitID))
        didStop(id)
    }

    public mutating func didSettle(_ id: UUID) { samples.removeAll { $0.workoutID == id } }

    /// Call after every new state. Turning saving off and on again needs a new announcement.
    public mutating func update(with state: WatchState) {
        if let workout = state.workout, workout.id == announced, !workout.savesToHealth { announced = nil }
    }

    /// - Parameters:
    ///   - isRunning: whether a workout session for `recording` is alive.
    ///   - canSave: whether the user lets Chalk write workouts to Health.
    ///   - failed: steps that did not work just now, so that one of them cannot hold up the others.
    ///   - ending: the unconfirmed finish or discard for the current workout.
    public func nextStep(
        state: WatchState, ending: WatchCommand?, isRunning: Bool, canSave: Bool,
        failed: [Step] = [], pending: [WatchCommand] = [], now: Date = .now
    ) -> Step? {
        if let step = recordingStep(state: state, ending: ending, isRunning: isRunning, canSave: canSave, now: now) {
            return failed.contains(step) ? nil : step
        }
        return sampleSteps(state: state, pending: pending).first { !failed.contains($0) }
    }

    private func sampleSteps(state: WatchState, pending: [WatchCommand]) -> [Step] {
        let settling = samples.compactMap { sample -> Step? in
            switch state.ending(of: sample.workoutID)?.result {
            case .finished(_, recorder: .watch, let stored):
                guard let id = sample.healthKitID else { return .identify(sample.workoutID) }
                guard let stored else { return nil }
                return stored == id ? .settle(sample.workoutID) : .deleteSample(sample.workoutID)
            case .finished, .discarded:
                return .deleteSample(sample.workoutID)
            case nil:
                return sample.healthKitID == nil ? .identify(sample.workoutID) : nil
            }
        }
        // A correction may replace the sample, so its first ID has to be settled before.
        let correcting = state.corrections.filter { correction in
            correction.workoutID != recording
                && !samples.contains { $0.workoutID == correction.workoutID }
                && !pending.contains {
                    guard case .sampleCorrected(correction.revision, _) = $0.action else { return false }
                    return $0.workoutID == correction.workoutID
                }
        }
        return settling + correcting.map(Step.correct)
    }

    private func recordingStep(
        state: WatchState, ending: WatchCommand?, isRunning: Bool, canSave: Bool, now: Date
    ) -> Step? {
        if let recording {
            if let result = state.ending(of: recording)?.result {
                guard case .finished(let end, recorder: .watch, healthKitID: nil) = result else { return .drop(recording) }
                return isRunning ? .save(recording, endedAt: end) : .recover(recording)
            }
            if let ending, ending.workoutID == recording {
                guard now >= ending.createdAt.addingTimeInterval(Self.grace) else { return nil }
                guard ending.action == .finish, announced == recording else { return .drop(recording) }
                return isRunning ? .save(recording, endedAt: ending.createdAt) : .recover(recording)
            }
            guard let workout = state.workout, workout.id == recording else { return .drop(recording) }
            guard isRunning else { return .start(recording) }
            if canSave, workout.savesToHealth, workout.recorder == .phone, announced != recording {
                return .announce(recording)
            }
        } else if let workout = state.workout, ending == nil, !closed.contains(workout.id) {
            return .start(workout.id)
        }
        return nil
    }

    /// Whether nobody seems to be using the workout any more. A session must not run until the battery is empty.
    public static func isAbandoned(lastActivity: Date, isPhoneReachable: Bool, now: Date = .now) -> Bool {
        now.timeIntervalSince(lastActivity) > (isPhoneReachable ? 6 : 1) * 3600
    }
}
