import ChalkCore
import SwiftUI
import UIKit

/// The workout in progress: one set at a time, the rest between them, and everything else a tap away.
struct ActiveWorkoutView: View {
    @State private var editor: WorkoutEditor
    @State private var sheet: WorkoutSheet?
    /// What to do once the sheet has closed. Two things cannot open or close at the same time.
    @State private var isDiscardRequested = false
    @State private var detailExerciseID: String?
    /// Whether a running rest fills the screen. It stays small once the user went back to a set.
    @State private var isRestOpen: Bool
    @State private var ending: Ending?
    @FocusState private var focus: WorkoutEntryField?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.confirm) private var confirm
    @Environment(AppRouter.self) private var router
    @Environment(RestTimer.self) private var restTimer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let cyclePrompt: CyclePrompt
    private let onFinish: (FinishedWorkoutSummary) -> Void
    private let onDiscardError: (any Error) -> Void

    init(
        workout: Workout, app: AppModel, onFinish: @escaping (FinishedWorkoutSummary) -> Void,
        onDiscardError: @escaping (any Error) -> Void
    ) {
        _editor = State(initialValue: WorkoutEditor(
            workout: workout, session: app.session, library: app.library,
            settings: app.settings, restTimer: app.restTimer))
        _isRestOpen = State(initialValue: app.restTimer.isRunning())
        cyclePrompt = app.cyclePrompt
        self.onFinish = onFinish
        self.onDiscardError = onDiscardError
    }

    var body: some View {
        let rest = openRest
        VStack(spacing: 0) {
            // Gone before the workout ends, so that nothing draws a workout that was just deleted.
            if ending == nil {
                ZStack {
                    stage(isCovered: rest != nil).accessibilityHidden(rest != nil)
                    if let rest {
                        RestScreen(
                            interval: rest.interval, next: rest.next, editor: editor, actions: actions, onEdit: edit)
                            .transition(.opacity)
                    }
                }
                .animation(reduceMotion ? nil : Motion.fade, value: rest != nil)
                if focus != nil {
                    // Not a keyboard toolbar: that one floats over the screen from iOS 26 and can cover the field.
                    WorkoutKeyboardBar(
                        editor: editor, onNext: { focus = editor.nextField }, onShowPlates: { sheet = .plates($0) },
                        onDone: { focus = nil })
                }
            } else {
                Spacer(minLength: 0)
            }
        }
        .onChange(of: focus) { editor.focusChanged(to: focus) }
        .onChange(of: ending) { end() }
        .onChange(of: restTimer.endDate == nil) { _, isOver in isRestOpen = !isOver && focus == nil }
        .onChange(of: editor.completions) { isRestOpen = true }
        .overlay(alignment: .top) { RecordBanner(announcement: $editor.announcement) }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarStays()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Hide Workout", systemImage: "chevron.down") { router.isWorkoutOpen = false }
                    .accessibilityHint("The workout goes on")
                    .modifier(WhiteBarButton(isOn: rest != nil))
            }
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(title).font(.caption).opacity(0.8).lineLimit(1)
                    WorkoutElapsedTime(start: editor.workout.startedAt)
                }
                .foregroundStyle(rest == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
            }
            ToolbarItem(placement: .confirmationAction) {
                FinishWorkoutButton(editor: editor, action: requestFinish)
                    .modifier(WhiteBarButton(isOn: rest != nil))
            }
        }
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(rest == nil ? nil : .dark, for: .navigationBar)
        .navigationDestination(item: $detailExerciseID) { ExerciseDetailView(exerciseID: $0) }
        .sheet(item: $sheet, onDismiss: sheetDidClose) { content(of: $0) }
        .errorAlert(sheet == nil ? $editor.error : .constant(nil))
        .sensoryFeedback(.success, trigger: editor.completions)
        .modifier(KeepScreenAwake())
        .onAppear(perform: editor.loadHistory)
        // Only ever comes in on a screen nobody has used yet, so nothing moves under a finger.
        .task {
            await cyclePrompt.ask(about: editor.workout.id) { editor.isFromPlan && editor.isUntouched }
        }
        // Sets can also be unticked on the watch.
        .onChange(of: editor.workout.completedSets.count) { editor.removeOutdatedAnswers() }
        .onChange(of: editor.planChanges) {
            editor.showPlanChanges()
            if editor.adjustment?.isLighter == true { cyclePrompt.answer(.lighter) }
        }
        .onDisappear { editor.flush() }
        .onChange(of: scenePhase) { if scenePhase != .active { editor.flush() } }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) {
            selectNumber(in: $0.object as? UITextField)
        }
    }

    private enum Ending { case finish, discard }

    private var title: String {
        editor.workout.title.isEmpty ? String(localized: "Workout") : editor.workout.title
    }

    /// The rest that fills the screen. None after the last set, when there is nothing left to rest for.
    private var openRest: (interval: ClosedRange<Date>, next: WorkoutSet)? {
        guard isRestOpen, focus == nil, ending == nil, let interval = restTimer.interval,
              let next = editor.workout.nextUnfinishedSet else { return nil }
        return (interval, next)
    }

    @ViewBuilder private func stage(isCovered: Bool) -> some View {
        if let set = editor.currentSet, let exercise = set.exercise {
            SetScreen(
                set: set, exercise: exercise, editor: editor, focus: $focus, actions: actions, isCovered: isCovered)
        } else {
            NoSetScreen(editor: editor, actions: actions)
        }
    }

    @ViewBuilder private func content(of sheet: WorkoutSheet) -> some View {
        switch sheet {
        case .upNext:
            UpNextSheet(editor: editor, adjust: adjust) {
                isDiscardRequested = true
                self.sheet = nil
            }
            .confirmationHost()
        case .addExercises: ExercisePicker(onPick: editor.add)
        case .plates(let target): PlateCalculatorSheet(target: target)
        case .avoid(let target):
            AvoidExerciseSheet(exerciseID: target.exerciseID) { editor.replaceExercise(target.id, with: $0) }
        }
    }

    // MARK: Actions

    private var adjust: AdjustToday { AdjustToday(editor: editor, prompt: cyclePrompt, unfocus: { focus = nil }) }

    private var actions: WorkoutActions {
        WorkoutActions(
            adjust: adjust, show: show, showDetails: { detailExerciseID = $0 }, tick: tick, focus: { focus = $0 },
            openRest: {
                editor.followWorkout()
                isRestOpen = true
            },
            finish: requestFinish, discard: requestDiscard)
    }

    private func show(_ sheet: WorkoutSheet) {
        focus = nil
        self.sheet = sheet
    }

    private func tick(_ set: WorkoutSet) {
        guard let exercise = set.exercise else { return }
        focus = editor.toggle(set, in: exercise)
    }

    /// Goes from the rest screen back to a set, while the rest goes on.
    private func edit(_ set: WorkoutSet) {
        editor.show(set)
        isRestOpen = false
    }

    private func sheetDidClose() {
        guard isDiscardRequested else { return }
        isDiscardRequested = false
        requestDiscard()
    }

    /// Selects a prefilled number so typing replaces it. SwiftUI's own selection needs one more state per field.
    private func selectNumber(in field: UITextField?) {
        guard let field, [.decimalPad, .numberPad, .numbersAndPunctuation].contains(field.keyboardType) else { return }
        // Fields on other screens send this notification too.
        Task { if focus?.setValue != nil { field.selectAll(nil) } }
    }

    // MARK: Ending

    private func requestFinish() {
        focus = nil
        editor.flush()
        guard editor.canFinish else {
            return confirm(
                Text("No sets done yet"),
                message: Text("Tick at least one set to save this workout, or discard it."),
                button: "Discard Workout") { ending = .discard }
        }
        guard editor.unfinishedSetCount > 0 else { return ending = .finish }
        confirm(
            Text("Finish workout?"),
            message: Text("^[\(editor.unfinishedSetCount) unfinished set](inflect: true) will be removed."),
            button: "Finish Workout", role: nil) { ending = .finish }
    }

    private func requestDiscard() {
        focus = nil
        confirm(
            Text("Discard this workout?"), message: Text("Everything you logged in it will be deleted."),
            button: "Discard Workout") { ending = .discard }
    }

    /// Runs once the workout is off the screen.
    private func end() {
        switch ending {
        case .finish:
            if let summary = editor.finish() { onFinish(summary) } else { ending = nil }
        case .discard:
            guard let error = editor.discard() else { return }
            onDiscardError(error)
            ending = nil // the workout may still be there
        case nil: break
        }
    }
}

/// Before iOS 26 the buttons of a navigation bar have no background, and the accent color is lost on the rest screen.
private struct WhiteBarButton: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26, *) { content } else { content.tint(isOn ? .white : nil) }
    }
}
