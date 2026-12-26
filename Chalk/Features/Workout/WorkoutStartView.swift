import ChalkCore
import SwiftData
import SwiftUI

/// The Workout tab while no workout is in progress.
struct WorkoutStartView: View {
    /// Set when the last workout was discarded but that is not stored yet.
    let discardError: (any Error)?
    let onStartEmpty: () -> Void
    let onStartRoutine: (Routine) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @State private var sheet: WorkoutStartSheet?
    /// What a sheet asked for, done once it has closed.
    @State private var exit: Exit?
    @State private var error: (any Error)?

    private enum Exit { case start(Routine), delete(TrainingPlan) }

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
            PlanListSection(sheet: $sheet, onStart: onStartRoutine)
            RoutineListSection(sheet: $sheet, onStart: onStartRoutine)
        }
        .sheet(item: $sheet, onDismiss: finishExit) { content(of: $0) }
        .errorAlert($error)
        .onAppear(perform: resumeRoutine)
        .navigationTitle("Workout")
    }

    @ViewBuilder
    private func content(of sheet: WorkoutStartSheet) -> some View {
        switch sheet {
        case .newRoutine: RoutineEditorView()
        case .routine(let routine): RoutineDetailView(routine: routine) { exit = .start(routine) }
        case .editRoutine(let routine): RoutineEditorView(routine: routine)
        case .unsavedRoutine(let source): RoutineEditorView(unsaved: source)
        case .newPlan: PlanBuilderSheet()
        case .plan(let plan):
            PlanDetailView(plan: plan) { action in
                switch action {
                case .start(let routine): exit = .start(routine)
                case .delete: exit = .delete(plan)
                }
            }
        case .reviewPlan(let plan): PlanReviewSheet(plan: plan)
        }
    }

    /// Opens the routine that was being edited when iOS closed the app.
    private func resumeRoutine() {
        guard let source = app.routineToResume else { return }
        app.routineToResume = nil
        switch source {
        case .new:
            sheet = .newRoutine
        case .routine(let id):
            do {
                let routine = try RoutineStore(context: context).all().first { $0.id == id }
                sheet = routine.map { .editRoutine($0) } ?? .unsavedRoutine(source)
            } catch {
                self.error = error
            }
        case .workout:
            sheet = .unsavedRoutine(source)
        }
    }

    /// Only once the sheet is gone, so the workout can present its own screen.
    private func finishExit() {
        guard let exit else { return }
        self.exit = nil
        switch exit {
        case .start(let routine):
            onStartRoutine(routine)
        case .delete(let plan):
            do {
                try withAnimation { try PlanStore(context: context).delete(plan) }
            } catch {
                self.error = error
            }
        }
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
