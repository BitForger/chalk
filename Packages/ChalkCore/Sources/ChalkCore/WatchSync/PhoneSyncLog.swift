import Foundation

/// What the phone must remember between launches to stay in step with the watch.
public struct PhoneSyncLog: Codable, Equatable, Sendable {
    public private(set) var applied: [UUID: Int] = [:]
    public private(set) var failures: [CommandFailure] = []
    /// Workouts that ended recently, or that the watch asked about, newest last.
    public private(set) var ended: [UUID] = []
    /// Finished workouts the watch still has to save, with the time to stop waiting.
    public private(set) var waiting: [UUID: Date] = [:]
    /// Changes to samples the watch wrote, until it confirms them. At most one per workout.
    public private(set) var corrections: [SampleCorrection] = []
    private var revision = 0

    public init() {}

    /// Grows with every call. Based on the clock so it keeps growing after a reinstall.
    public mutating func nextRevision(at date: Date = .now) -> Int {
        revision = max(revision + 1, Int(date.timeIntervalSince1970 * 1000))
        return revision
    }

    /// The commands not handled before, in the order they were made.
    public func unhandled(_ commands: [WatchCommand]) -> [WatchCommand] {
        var newest = applied
        return commands.sorted { $0.id.sequence < $1.id.sequence }.filter { command in
            guard command.id.sequence > newest[command.id.source] ?? 0 else { return false }
            newest[command.id.source] = command.id.sequence
            return true
        }
    }

    public mutating func markHandled(_ id: WatchCommand.ID, failure: String? = nil) {
        applied[id.source] = max(applied[id.source] ?? 0, id.sequence)
        if let failure { failures = (failures + [CommandFailure(id: id, message: failure)]).suffix(20) }
    }

    public mutating func markEnded(_ id: UUID) {
        ended = (ended.filter { $0 != id } + [id]).suffix(10)
    }

    public mutating func wait(for id: UUID, until date: Date) { waiting[id] = date }
    public mutating func stopWaiting(for id: UUID) { waiting[id] = nil }

    public mutating func correct(_ id: UUID, _ content: SampleCorrection.Content, at date: Date = .now) {
        let correction = SampleCorrection(workoutID: id, revision: nextRevision(at: date), content: content)
        corrections = (corrections.filter { $0.workoutID != id } + [correction]).suffix(50)
    }

    /// A newer correction of the same workout stays.
    public mutating func markCorrected(_ id: UUID, revision: Int) {
        corrections.removeAll { $0.workoutID == id && $0.revision <= revision }
    }

    /// Whether a watch has ever answered.
    public var hasMetWatch: Bool { !applied.isEmpty }

    public func overdue(at date: Date = .now) -> [UUID] {
        waiting.filter { $0.value <= date }.map(\.key)
    }
}
