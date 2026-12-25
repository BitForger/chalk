import Foundation

/// Something the user or the workout recording did on the watch.
public struct WatchCommand: Codable, Equatable, Sendable, Identifiable {
    /// Commands from one watch are numbered in the order they were made.
    public struct ID: Codable, Hashable, Sendable {
        public var source: UUID
        public var sequence: Int

        public init(source: UUID, sequence: Int) {
            self.source = source
            self.sequence = sequence
        }
    }

    public enum Action: Codable, Equatable, Sendable {
        case changeSet(UUID, SetChange)
        /// Ticks a set off, or takes the tick away, together with the values shown at that moment.
        case completeSet(UUID, SetChange, isCompleted: Bool)
        case startRest(seconds: Double)
        case skipRest
        /// Takes the workout easier, or goes back. An older phone cannot read this, and would then read none
        /// of the commands, so only send it when `WorkoutSnapshot.isLighter` is not `nil`.
        case setLighter(Bool)
        case finish
        case discard
        /// The watch is recording this workout and can save it to Health.
        case recordingStarted
        /// The watch stopped recording and will not save anything.
        case recordingFailed
        case recordingSaved(healthKitID: UUID)
        /// A `SampleCorrection` is done. `nil` when Health holds no sample from the watch for this workout.
        case sampleCorrected(revision: Int, healthKitID: UUID?)
    }

    public var id: ID
    public var workoutID: UUID
    public var createdAt: Date
    public var action: Action

    public init(id: ID, workoutID: UUID, createdAt: Date, action: Action) {
        self.id = id
        self.workoutID = workoutID
        self.createdAt = createdAt
        self.action = action
    }

    /// Commands made by the user, as opposed to the recording.
    public var isUserAction: Bool {
        switch action {
        case .recordingStarted, .recordingFailed, .recordingSaved, .sampleCorrected: false
        default: true
        }
    }
}

public enum WatchCommandError: LocalizedError, Equatable {
    case workoutMissing, workoutEnded, setMissing, workoutContinued

    public var errorDescription: String? {
        switch self {
        case .workoutMissing: String(localized: "That workout is no longer on your iPhone.", bundle: .module)
        case .workoutEnded: String(localized: "That workout has already ended on your iPhone.", bundle: .module)
        case .setMissing: String(localized: "That set was removed on your iPhone.", bundle: .module)
        case .workoutContinued:
            String(localized: "The workout continued on your iPhone, so it was not ended.", bundle: .module)
        }
    }
}

extension WorkoutSnapshot {
    /// This workout as it will look once the phone has handled `commands`.
    public func applying(_ commands: [WatchCommand]) -> WorkoutSnapshot {
        var result = self
        for command in commands where command.workoutID == id {
            switch command.action {
            case .changeSet(let setID, let change):
                result.update(setID) { $0.values = change.applied(to: $0.values) }
            case .completeSet(let setID, let change, let isCompleted):
                result.update(setID) {
                    $0.values = change.applied(to: $0.values)
                    $0.isCompleted = isCompleted
                }
                if isCompleted, startsRest, let seconds = result.location(of: setID)?.exercise.restSeconds, seconds > 0 {
                    result.rest = Rest(end: command.createdAt.addingTimeInterval(seconds), duration: seconds)
                }
            case .startRest(let seconds):
                result.rest = Rest(end: command.createdAt.addingTimeInterval(seconds), duration: seconds)
            case .skipRest:
                result.rest = nil
            case .setLighter(let isLighter):
                // Only the choice itself. The phone decides which sets and weights change.
                if result.isLighter != nil { result.isLighter = isLighter }
            case .finish, .discard, .recordingStarted, .recordingFailed, .recordingSaved, .sampleCorrected:
                break
            }
        }
        return result
    }

    private mutating func update(_ setID: UUID, _ change: (inout Set) -> Void) {
        for index in exercises.indices {
            guard let set = exercises[index].sets.firstIndex(where: { $0.id == setID }) else { continue }
            change(&exercises[index].sets[set])
        }
    }
}
