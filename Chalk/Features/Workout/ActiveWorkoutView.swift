import ChalkCore
import SwiftUI
import UIKit

/// The workout in progress.
struct ActiveWorkoutView: View {
    @State private var editor: WorkoutEditor
    @State private var isAddingExercises = false
    @State private var isReordering = false
    @State private var isShowingMuscles = false
    @State private var plateWeight: PlateCalculatorTarget?
    @State private var detailExerciseID: String?
    @State private var avoiding: AvoidTarget?
    @State private var contentWidth: CGFloat = 0
    @State private var hasScrolled = false
    @State private var ending: Ending?
    @FocusState private var focus: WorkoutEntryField?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.confirm) private var confirm
    @Environment(RestTimer.self) private var restTimer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let cycle: CycleService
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
        cycle = app.cycle
        cyclePrompt = app.cyclePrompt
        self.onFinish = onFinish
        self.onDiscardError = onDiscardError
    }

    var body: some View {
        let exercises = editor.workout.orderedExercises
        let supersets = WorkoutSupersets.positions(exercises)
        // A bottom safe area inset would make the list scroll the focused field out of view.
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                // Gone before the workout ends. Otherwise the list starts to animate its rows away while the screen
                // is replaced, and UIKit never reports the end of those animations.
                if ending == nil {
                    List {
                        WorkoutHeaderSection(editor: editor, focus: $focus)
                        if !exercises.isEmpty {
                            WorkoutMusclesSection(workout: editor.workout, onShow: showMuscles)
                        }
                        if editor.isFromPlan || editor.adjustment != nil {
                            AdjustTodaySection(adjust: adjustToday, isCycleOn: cycle.isOn)
                        }
                        ForEach(exercises) { exercise in
                            ActiveExerciseSection(
                                exercise: exercise, superset: supersets[exercise.id],
                                canJoinNext: canJoinNext(exercise, in: exercises, supersets),
                                editor: editor, focus: $focus,
                                onShowDetails: { detailExerciseID = exercise.exerciseID },
                                onReorder: { isReordering = true }, onShowPlates: { plateWeight = $0 },
                                onAvoid: { avoid(exercise) })
                        }
                        Section {
                            Button("Add Exercises", systemImage: "plus") { isAddingExercises = true }
                                .bold()
                                .frame(maxWidth: .infinity, minHeight: 44)
                        } footer: {
                            if exercises.isEmpty {
                                Text("Add your first exercise to start logging sets.")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .listSectionSpacing(.compact)
                    .contentMargins(.horizontal, sideMargin, for: .scrollContent)
                    .scrollDismissesKeyboard(.interactively)
                    .onScrollPhaseChange { _, phase in if phase == .interacting { hasScrolled = true } }
                    if focus == nil {
                        RestTimerBar()
                            .padding(.horizontal, listMargin)
                    } else {
                        // Not a keyboard toolbar: that one floats over the list from iOS 26 and covers the focused field.
                        WorkoutKeyboardBar(
                            editor: editor,
                            onNext: { moveFocus(to: editor.nextField, proxy) },
                            onShowPlates: { plateWeight = $0 },
                            onDone: { focus = nil })
                    }
                } else {
                    Spacer(minLength: 0)
                }
            }
            .background(Color(.systemGroupedBackground), ignoresSafeAreaEdges: .all)
            // On the whole stack, so the list makes room for the rest card as it slides.
            .animation(reduceMotion ? nil : Motion.row, value: restTimer.endDate == nil)
            .onChange(of: focus) {
                editor.focusChanged(to: focus)
                revealFocusedRow(proxy)
            }
        }
        .onChange(of: ending) { end() }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { contentWidth = $0 }
        .overlay(alignment: .top) { RecordBanner(announcement: $editor.announcement) }
        .navigationTitle(editor.workout.title.isEmpty ? String(localized: "Workout") : editor.workout.title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarStays()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu("Workout Options", systemImage: "ellipsis.circle") {
                    Button("Reorder Exercises", systemImage: "arrow.up.arrow.down") { isReordering = true }
                        .disabled(exercises.count < 2)
                    if editor.isFromPlan || editor.adjustment != nil {
                        AdjustTodayMenu(adjust: adjustToday)
                    }
                    Button("Discard Workout", systemImage: "trash", role: .destructive, action: requestDiscard)
                }
            }
            ToolbarItem(placement: .principal) { WorkoutElapsedTime(start: editor.workout.startedAt) }
            ToolbarItem(placement: .confirmationAction) {
                FinishWorkoutButton(editor: editor, action: requestFinish)
            }
        }
        .navigationDestination(item: $detailExerciseID) { ExerciseDetailView(exerciseID: $0) }
        .sheet(isPresented: $isAddingExercises) { ExercisePicker(onPick: editor.add) }
        .sheet(isPresented: $isReordering) { ReorderExercisesView(editor: editor) }
        .sheet(item: $plateWeight) { PlateCalculatorSheet(target: $0) }
        .sheet(isPresented: $isShowingMuscles) { WorkoutMusclesSheet(workout: editor.workout) }
        // Here and not on the exercise, whose section a swap can replace.
        .sheet(item: $avoiding) { target in
            AvoidExerciseSheet(exerciseID: target.exerciseID) { editor.replaceExercise(target.id, with: $0) }
        }
        .errorAlert($editor.error)
        .sensoryFeedback(.success, trigger: editor.completions)
        .modifier(KeepScreenAwake())
        .onAppear(perform: editor.loadHistory)
        // Only ever comes in on a screen nobody has used yet, so nothing moves under a finger.
        .task {
            await cyclePrompt.ask(about: editor.workout.id) {
                editor.isFromPlan && editor.isUntouched && !hasScrolled
            }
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

    /// The exercise the user asked to avoid, by its place in the workout.
    private struct AvoidTarget: Identifiable {
        let id: UUID
        let exerciseID: String
    }

    private func avoid(_ exercise: WorkoutExercise) {
        focus = nil
        avoiding = AvoidTarget(id: exercise.id, exerciseID: exercise.exerciseID)
    }

    private func showMuscles() {
        focus = nil
        isShowingMuscles = true
    }

    private var adjustToday: AdjustToday {
        AdjustToday(editor: editor, prompt: cyclePrompt, unfocus: { focus = nil })
    }

    /// Keeps rows at a readable width on iPad.
    private var sideMargin: CGFloat? { contentWidth > 760 ? (contentWidth - 720) / 2 : nil }

    /// Where the list's cards start, so the rest card below lines up with them.
    private var listMargin: CGFloat {
        if let sideMargin { return sideMargin }
        if #available(iOS 26, *), contentWidth < 414 { return 16 }
        return 20
    }

    private func canJoinNext(
        _ exercise: WorkoutExercise, in exercises: [WorkoutExercise], _ supersets: [UUID: WorkoutSupersets.Position]
    ) -> Bool {
        guard exercise !== exercises.last else { return false }
        return supersets[exercise.id].map { $0.index == $0.count - 1 } ?? true
    }

    /// Selects a prefilled number so typing replaces it. SwiftUI's own selection needs one more state per field.
    private func selectNumber(in field: UITextField?) {
        guard let field, [.decimalPad, .numberPad, .numbersAndPunctuation].contains(field.keyboardType) else { return }
        // Fields on other screens send this notification too.
        Task { if focus?.setValue != nil { field.selectAll(nil) } }
    }

    private func moveFocus(to field: WorkoutEntryField?, _ proxy: ScrollViewProxy) {
        guard let field, let setID = field.setID else { return focus = nil }
        guard setID != focus?.setID else { return focus = field }
        // The next row may not exist until it is scrolled into view.
        proxy.scrollTo(setID)
        Task { focus = field }
    }

    /// The system only brings the cursor into view, which can leave half of the field covered.
    private func revealFocusedRow(_ proxy: ScrollViewProxy) {
        guard let setID = focus?.setID else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(350)) // until the keyboard is up
            if focus?.setID == setID { withAnimation { proxy.scrollTo(setID) } }
        }
    }

    private func requestFinish() {
        focus = nil
        guard editor.canFinish else {
            // Says why not, and leaves the list where it is.
            if let summary = editor.finish() { onFinish(summary) }
            return
        }
        guard editor.unfinishedSetCount > 0 else { return ending = .finish }
        confirm(
            Text("Finish workout?"),
            message: Text("^[\(editor.unfinishedSetCount) unfinished set](inflect: true) will be removed."),
            button: "Finish Workout", role: nil) { ending = .finish }
    }

    private func requestDiscard() {
        confirm(
            Text("Discard this workout?"), message: Text("Everything you logged in it will be deleted."),
            button: "Discard Workout") { ending = .discard }
    }

    /// Runs once the list is gone.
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
