import Foundation

/// Changes Health does not have yet, at most one per workout. Kept on disk so they survive a relaunch.
struct HealthQueue: Codable {
    enum Action: String, Codable {
        case save, delete
    }

    struct Entry: Codable {
        let workoutID: UUID
        var action: Action
        /// The sample to delete. The workout itself is already gone by then.
        var healthKitID: UUID?
        var failures = 0
    }

    struct Problem: Codable, Equatable {
        let date: Date
        let message: String
    }

    private(set) var entries: [Entry] = []
    var lastProblem: Problem?

    subscript(workoutID: UUID) -> Entry? {
        get { entries.first { $0.workoutID == workoutID } }
        set {
            let index = entries.firstIndex { $0.workoutID == workoutID }
            switch (index, newValue) {
            case (let index?, let entry?): entries[index] = entry
            case (let index?, nil): entries.remove(at: index)
            case (nil, let entry?): entries.append(entry)
            case (nil, nil): break
            }
        }
    }
}
