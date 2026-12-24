import ChalkCore
import Foundation

/// What to call a workout the user never named.
nonisolated enum WorkoutTitle {
    static func text(
        title: String, startedAt: Date, primaryMuscles: [Muscle], calendar: Calendar = .current
    ) -> String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return title }
        let muscles = mostFrequent(primaryMuscles).prefix(2).map(\.name)
        if !muscles.isEmpty { return muscles.formatted(.list(type: .and)) }
        return switch calendar.component(.hour, from: startedAt) {
        case 5..<12: String(localized: "Morning Workout")
        case 12..<17: String(localized: "Afternoon Workout")
        case 17..<22: String(localized: "Evening Workout")
        default: String(localized: "Night Workout")
        }
    }

    /// Most frequent first; ties keep the order they were trained in.
    private static func mostFrequent(_ muscles: [Muscle]) -> [Muscle] {
        var order: [Muscle] = []
        var counts: [Muscle: Int] = [:]
        for muscle in muscles {
            if counts[muscle] == nil { order.append(muscle) }
            counts[muscle, default: 0] += 1
        }
        return order.enumerated()
            .sorted { (counts[$0.element]!, $1.offset) > (counts[$1.element]!, $0.offset) }
            .map(\.element)
    }
}
