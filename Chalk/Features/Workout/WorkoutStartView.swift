import ChalkCore
import SwiftUI

/// The Workout tab while no workout is in progress.
struct WorkoutStartView: View {
    /// Set when the last workout was discarded but that is not stored yet.
    let discardError: (any Error)?
    let onStartEmpty: () -> Void
    let onStartRoutine: (Routine) -> Void

    var body: some View {
        List {
            if let discardError {
                Label(discardError.localizedDescription, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }
            Section {
                Button(action: onStartEmpty) {
                    Label("Start Empty Workout", systemImage: "plus")
                        .font(.headline)
                        .foregroundStyle(.white) // lists tint a label's icon, which hides it on the button
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            PlanListSection(onStart: onStartRoutine)
            RoutineListSection(onStart: onStartRoutine)
        }
        .navigationTitle("Workout")
    }

    /// A title by time of day, so an unnamed workout still reads well in the history.
    static func suggestedTitle(at date: Date = .now, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: date) {
        case 5..<12: String(localized: "Morning Workout")
        case 12..<17: String(localized: "Afternoon Workout")
        case 17..<22: String(localized: "Evening Workout")
        default: String(localized: "Night Workout")
        }
    }
}
