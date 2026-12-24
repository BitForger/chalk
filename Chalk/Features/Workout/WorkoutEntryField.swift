import Foundation

/// Every place on the workout screen that takes typing.
enum WorkoutEntryField: Hashable {
    case title, notes
    case exerciseNotes(UUID)
    case set(UUID, SetEntryValue)

    var setValue: SetEntryValue? {
        if case .set(_, let value) = self { value } else { nil }
    }

    var setID: UUID? {
        if case .set(let id, _) = self { id } else { nil }
    }
}
