import Foundation

/// Decides how often to ask about a lighter workout.
///
/// Stored on disk: two small counters, and nothing else. No dates, phases, estimates or workout IDs,
/// because settings files end up in device backups and any of those would tell when someone's period was.
///
/// The skip counter only goes down on workouts where Chalk could have asked. A single look at it says
/// nothing about timing. Someone comparing two copies of the settings taken at different times could tell
/// that such a workout happened in between, but not when.
@MainActor
public final class CyclePromptPolicy {
    public enum Answer: Sendable { case asPlanned, lighter }

    static let asPlannedKey = "cyclePrompt.asPlannedInARow"
    static let skipsKey = "cyclePrompt.skipsLeft"
    private static let patience = 3
    private static let maximumSkips = 8

    private let defaults: UserDefaults?
    private var asPlannedInARow: Int
    private var skipsLeft: Int
    /// In memory only.
    private var seen: Set<UUID> = []
    private var unanswered: Set<UUID> = []

    /// Without `defaults` the counters are lost on exit.
    public init(defaults: UserDefaults?) {
        self.defaults = defaults
        asPlannedInARow = defaults?.integer(forKey: Self.asPlannedKey) ?? 0
        skipsLeft = defaults?.integer(forKey: Self.skipsKey) ?? 0
    }

    /// Call only for a workout where there is something to ask. `true` at most once per workout.
    public func shouldAsk(for workoutID: UUID) -> Bool {
        guard seen.insert(workoutID).inserted else { return false }
        if skipsLeft > 0 {
            skipsLeft -= 1
            persist()
            return false
        }
        unanswered.insert(workoutID)
        return true
    }

    /// A prompt that is dismissed without an answer changes nothing.
    public func answer(_ answer: Answer, for workoutID: UUID) {
        guard unanswered.remove(workoutID) != nil else { return }
        switch answer {
        case .lighter:
            asPlannedInARow = 0
            skipsLeft = 0
        case .asPlanned:
            // From the third in a row: skip 2, then 4, 6 and 8.
            let limit = Self.patience - 1 + Self.maximumSkips / 2
            asPlannedInARow = min(asPlannedInARow + 1, limit)
            skipsLeft = max(0, asPlannedInARow - Self.patience + 1) * 2
        }
        persist()
    }

    public func reset() {
        asPlannedInARow = 0
        skipsLeft = 0
        seen = []
        unanswered = []
        persist()
    }

    private func persist() {
        for (key, value) in [(Self.asPlannedKey, asPlannedInARow), (Self.skipsKey, skipsLeft)] {
            if value == 0 { defaults?.removeObject(forKey: key) } else { defaults?.set(value, forKey: key) }
        }
    }
}
