import Foundation

/// The watch's list of commands the phone has not confirmed. Save it after every change.
public struct WatchOutbox: Codable, Equatable, Sendable {
    public let source: UUID
    public private(set) var pending: [WatchCommand] = []
    private var lastSequence = 0

    public init(source: UUID = UUID()) {
        self.source = source
    }

    @discardableResult
    public mutating func add(_ action: WatchCommand.Action, workoutID: UUID, at date: Date = .now) -> WatchCommand {
        lastSequence += 1
        let command = WatchCommand(
            id: .init(source: source, sequence: lastSequence), workoutID: workoutID, createdAt: date, action: action)
        pending.append(command)
        return command
    }

    /// Drops what the phone has handled and returns the user's commands among them that failed.
    public mutating func acknowledge(_ state: WatchState) -> [CommandFailure] {
        guard let applied = state.applied[source] else { return [] }
        let handled = pending.filter { $0.id.sequence <= applied }
        pending.removeAll { $0.id.sequence <= applied }
        return state.failures.filter { failure in handled.contains { $0.id == failure.id && $0.isUserAction } }
    }

    /// The unconfirmed request to finish or discard this workout.
    public func ending(of workoutID: UUID) -> WatchCommand? {
        pending.last { $0.workoutID == workoutID && ($0.action == .finish || $0.action == .discard) }
    }
}
