import ChalkCore
import Foundation
import Observation

/// The state behind the live workout screen.
///
/// Typing only changes `draft`, which just the focused field reads, so the rest of the screen stays still.
/// The typed values are saved a second after the last keystroke, when the field loses focus, before any
/// other change, and when the app leaves the foreground.
@Observable
final class WorkoutEditor {
    let workout: Workout
    var error: (any Error)?
    private(set) var focused: WorkoutEntryField?
    private(set) var draft = "" {
        didSet {
            guard let value = focused?.setValue, format.parse(draft, for: value) == .invalid else { return readableDraft = draft }
        }
    }
    /// Records broken so far, by set ID.
    private(set) var records: [UUID: [RecordKind]] = [:]
    /// The record to announce. Replaced by the next one, cleared by the view.
    var announcement: RecordAnnouncement?
    /// Goes up with every completed set. Drives the haptics.
    private(set) var completions = 0
    /// The set ticked last on this screen, for saying so while resting.
    private(set) var lastCompletedID: UUID?
    private var previous: [String: [LoggedSetValues]] = [:]
    /// Advice for the exercises of a workout from a routine, by workout exercise ID. Read from history only,
    /// so nothing on screen changes while sets are being logged.
    private(set) var readings: [UUID: ProgressionReader.Reading] = [:]
    /// Only a workout from a plan can be made lighter or shorter.
    private(set) var isFromPlan = false
    /// How today's workout was adjusted, or `nil` when it is as planned.
    private(set) var adjustment: SessionAdjustment?
    /// Sets the adjustment took out. `nil` when that is not known, as after a relaunch.
    private(set) var setsTakenOut: Int?
    /// Answers to "Did that feel steady?", by workout exercise ID.
    private(set) var steady: [UUID: Bool] = [:]
    /// Numbers changed with the buttons beside them and not saved yet.
    private var stepped: [WorkoutEntryField: Double] = [:]
    /// The set the user went to. `nil` while following the workout to the next set to do.
    private(set) var chosenSetID: UUID?

    /// The last draft that made sense as a number.
    @ObservationIgnored private var readableDraft = ""
    @ObservationIgnored private var hasChangedAnything = false
    /// `WorkoutSessionStore.planChanges` when the adjustment and the answers were last read.
    @ObservationIgnored private var seenPlanChanges: Int
    @ObservationIgnored private var pending: [WorkoutEntryField: Change] = [:]
    @ObservationIgnored private var earlierRecords: [String: ExerciseRecords] = [:]
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let session: WorkoutSessionStore
    @ObservationIgnored private let library: ExerciseLibrary
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let restTimer: RestTimer

    struct RecordAnnouncement: Identifiable, Equatable {
        let id = UUID()
        let exerciseName: String
        let kinds: [RecordKind]
    }

    private enum Change {
        case text(String)
        case number(Double?, SetEntryValue)
    }

    init(
        workout: Workout, session: WorkoutSessionStore, library: ExerciseLibrary,
        settings: AppSettings, restTimer: RestTimer
    ) {
        self.workout = workout
        self.session = session
        seenPlanChanges = session.planChanges
        self.library = library
        self.settings = settings
        self.restTimer = restTimer
    }

    var format: SetEntryFormat { SetEntryFormat(weightUnit: settings.weightUnit) }

    // MARK: Typing

    /// What a field shows. `stored` is its saved value as text.
    func text(for field: WorkoutEntryField, stored: String) -> String {
        focused == field ? draft : stored
    }

    func focusChanged(to field: WorkoutEntryField?) {
        guard field != focused else { return }
        flush()
        removeOutdatedAnswers()
        focused = field
        draft = field.map(storedText) ?? ""
    }

    func type(_ text: String, in field: WorkoutEntryField) {
        focusChanged(to: field)
        guard text != draft else { return }
        draft = text
        guard let value = field.setValue else { return schedule(.text(text), for: field) }
        switch format.parse(format.typed(text, for: value), for: value) {
        case .empty: schedule(.number(nil, value), for: field)
        case .number(let number): schedule(.number(number, value), for: field)
        case .invalid: break
        }
    }

    /// Lays out a time as `1:30` while it is typed, and takes back characters that do not belong in a number. Called after the field has updated, because a text field
    /// ignores a different text that comes back while it is handing over its own.
    func tidyDraft() {
        guard let value = focused?.setValue else { return }
        guard format.parse(draft, for: value) != .invalid else { return draft = readableDraft }
        guard draft != format.text(0, for: value) else { return } // stepped down to 0:00
        let tidy = format.typed(draft, for: value)
        if tidy != draft { draft = tidy }
    }

    /// The number of a set, with changes that are not saved yet.
    func number(_ value: SetEntryValue, of set: WorkoutSet) -> Double? {
        guard !set.wasDeleted else { return nil }
        return stepped[.set(set.id, value)] ?? value.stored(in: set)
    }

    /// The minus and plus buttons beside a number. An empty one starts from its suggestion.
    func step(_ value: SetEntryValue, of set: WorkoutSet, up: Bool) {
        let field = WorkoutEntryField.set(set.id, value)
        if focused == field { return step(up: up) }
        guard !set.wasDeleted else { return }
        let stepped = format.stepped(
            number(value, of: set) ?? suggestion(for: value, in: set), for: value, up: up, weightStep: weightStep(for: set))
        self.stepped[field] = stepped
        schedule(.number(stepped, value), for: field)
    }

    /// One step of weight, in the user's unit. Dumbbells and machines go up in other steps than barbells.
    func weightStep(for set: WorkoutSet) -> Double {
        let steps = settings.weightSteps
        guard let exercise = set.exercise else { return steps.barbell }
        return steps.step(for: library.definition(for: exercise).equipment)
    }

    /// The minus and plus buttons above the keyboard. An empty field starts from its suggestion.
    func step(up: Bool) {
        guard let focused, let value = focused.setValue, let set = set(for: focused) else { return }
        let current = if case .number(let number, _) = pending[focused] { number } else { value.stored(in: set) }
        let number = format.stepped(
            current ?? suggestion(for: value, in: set), for: value, up: up, weightStep: weightStep(for: set))
        draft = format.text(number, for: value)
        schedule(.number(number, value), for: focused)
    }

    private func schedule(_ change: Change, for field: WorkoutEntryField) {
        hasChangedAnything = true
        pending[field] = change
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.flush() }
        }
    }

    /// Saves everything typed so far.
    func flush() {
        saveTask?.cancel()
        let edits = pending
        pending = [:]
        defer { if !stepped.isEmpty { stepped = [:] } }
        guard !edits.isEmpty, !workout.isDeleted, workout.modelContext != nil else { return }
        attempt {
            try session.edit(workout) { _ in
                for (field, change) in edits { apply(change, to: field) }
            }
        }
        refreshRecords()
    }

    private func apply(_ change: Change, to field: WorkoutEntryField) {
        switch (field, change) {
        case (.title, .text(let text)): workout.title = text
        case (.notes, .text(let text)): workout.notes = text
        case (.exerciseNotes(let id), .text(let text)):
            workout.orderedExercises.first { $0.id == id }?.notes = text
        case (.set, .number(let number, let value)):
            if let set = set(for: field) { value.store(number, in: set) }
        default: break
        }
    }

    private func set(for field: WorkoutEntryField) -> WorkoutSet? { field.setID.flatMap(set(withID:)) }

    private func set(withID id: UUID) -> WorkoutSet? {
        for exercise in workout.orderedExercises {
            if let set = exercise.orderedSets.first(where: { $0.id == id }) { return set }
        }
        return nil
    }

    private func storedText(for field: WorkoutEntryField) -> String {
        switch field {
        case .title: workout.title
        case .notes: workout.notes
        case .exerciseNotes(let id): workout.orderedExercises.first { $0.id == id }?.notes ?? ""
        case .set(_, let value): set(for: field).map { format.text(value.stored(in: $0), for: value) } ?? ""
        }
    }

    // MARK: Moving between fields

    /// The other number of the same set, when it comes after the focused one.
    var nextField: WorkoutEntryField? {
        guard let focused, let value = focused.setValue, let set = set(for: focused), let exercise = set.exercise else {
            return nil
        }
        let values = SetEntryValue.shown(for: library.definition(for: exercise).tracking)
        guard let index = values.firstIndex(of: value), index + 1 < values.count else { return nil }
        return .set(set.id, values[index + 1])
    }

    // MARK: The set on screen

    /// The set to show: the one the user went to, or else the next one to do. `nil` once all are done.
    var currentSet: WorkoutSet? {
        if let chosenSetID, let chosen = set(withID: chosenSetID) { return chosen }
        return workout.nextUnfinishedSet
    }

    func show(_ set: WorkoutSet) {
        flush()
        chosenSetID = set === workout.nextUnfinishedSet ? nil : set.id
    }

    /// Shows the first set of the exercise that is left to do, or its last one.
    func show(_ exercise: WorkoutExercise) {
        let sets = exercise.orderedSets
        if let set = sets.first(where: { !$0.isCompleted }) ?? sets.last { show(set) }
    }

    /// Back to the next set to do.
    func followWorkout() {
        flush()
        chosenSetID = nil
    }

    /// The exercise before or after the one on screen.
    func neighbor(of exercise: WorkoutExercise, offset: Int) -> WorkoutExercise? {
        // One without sets has nothing to show. Up Next has it.
        let exercises = workout.orderedExercises.filter { $0 === exercise || !$0.orderedSets.isEmpty }
        guard let index = exercises.firstIndex(where: { $0 === exercise }) else { return nil }
        return exercises.indices.contains(index + offset) ? exercises[index + offset] : nil
    }

    /// The next exercise of the superset when a round is not over yet, so there is no rest before it.
    func partnerWithoutRest(after set: WorkoutSet) -> WorkoutExercise? {
        guard let exercise = set.exercise, let superset = exercise.supersetID,
              let next = neighbor(of: exercise, offset: 1), next.supersetID == superset else { return nil }
        let round = exercise.orderedSets.count { $0.isCompleted && $0 !== set }
        let isBehind = next.orderedSets.count(where: \.isCompleted) <= round
        return isBehind && next.orderedSets.contains { !$0.isCompleted } ? next : nil
    }

    /// What to open the plate calculator with, when the focused field is a weight on a plate-loaded exercise.
    var focusedPlateTarget: PlateCalculatorTarget? {
        guard let focused, focused.setValue == .weight, let set = set(for: focused), let exercise = set.exercise,
              let style = library.definition(for: exercise).plateLoading else { return nil }
        if case .number(let kilograms) = format.parse(draft, for: .weight) {
            return PlateCalculatorTarget(kilograms: kilograms, style: style, exerciseID: exercise.exerciseID)
        }
        return suggestion(for: .weight, in: set).map {
            PlateCalculatorTarget(kilograms: $0, style: style, exerciseID: exercise.exerciseID)
        }
    }

    /// The weight to load for a set. Follows what is being typed or stepped.
    func plateKilograms(for set: WorkoutSet) -> Double? {
        if focused == .set(set.id, .weight) {
            switch format.parse(draft, for: .weight) {
            case .number(let kilograms): return kilograms
            case .empty: return suggestion(for: .weight, in: set)
            case .invalid: break
            }
        }
        return number(.weight, of: set) ?? suggestion(for: .weight, in: set)
    }

    // MARK: History

    /// Reads earlier performances again. Call when the screen appears, since history may have been edited.
    func loadHistory() {
        do {
            previous = [:]
            earlierRecords = [:]
            for id in Set(workout.orderedExercises.map(\.exerciseID)) { try loadHistory(for: id) }
            refreshRecords()
            try loadProgression()
        } catch {
            self.error = error
        }
    }

    /// Goes up when `showPlanChanges` may have something to do.
    var planChanges: Int { session.planChanges }

    /// Shows an adjustment or a removed answer that did not come from this screen, but from the watch.
    func showPlanChanges() {
        guard session.planChanges != seenPlanChanges, !workout.wasDeleted else { return }
        flush()
        loadHistory()
        setsTakenOut = nil // not known, as this screen did not do it
    }

    private func loadProgression() throws {
        seenPlanChanges = session.planChanges
        let reader = ProgressionReader(context: session.context, settings: settings)
        readings = [:]
        for exercise in workout.orderedExercises {
            readings[exercise.id] = try reader.reading(for: exercise, definition: library.definition(for: exercise))
        }
        steady = Dictionary(
            workout.orderedExercises.compactMap { exercise in exercise.isSteady.map { (exercise.id, $0) } },
            uniquingKeysWith: { first, _ in first })
        adjustment = workout.adjustment
        isFromPlan = try workout.routineID.flatMap { try PlanStore(context: session.context).plan(containing: $0) } != nil
        removeOutdatedAnswers()
    }

    private func loadHistory(for exerciseID: String) throws {
        guard previous[exerciseID] == nil else { return }
        let history = WorkoutHistory(context: session.context)
        earlierRecords[exerciseID] = try history.records(for: exerciseID)
        previous[exerciseID] = try history.previousSets(for: exerciseID).map(LoggedSetValues.init)
    }

    /// The set at the same position the last time this exercise was done. Warm-ups are matched with warm-ups,
    /// so skipping one does not offer its light weight for a working set.
    func previousSet(for set: WorkoutSet, in exercise: WorkoutExercise) -> LoggedSetValues? {
        guard !set.wasDeleted else { return nil }
        let isWarmUp = set.kind == .warmUp
        guard let earlier = previous[exercise.exerciseID]?.filter({ $0.isWarmUp == isWarmUp }),
              let index = exercise.orderedSets.filter({ ($0.kind == .warmUp) == isWarmUp }).firstIndex(where: { $0 === set }),
              earlier.indices.contains(index) else { return nil }
        return earlier[index]
    }

    /// Whether the exercise was never done before this workout.
    func isFirstTime(_ exercise: WorkoutExercise) -> Bool { previous[exercise.exerciseID]?.isEmpty == true }

    /// The number shown in an empty field, and used if the set is ticked without typing one.
    func suggestion(for value: SetEntryValue, in set: WorkoutSet) -> Double? {
        guard !set.wasDeleted else { return nil }
        return suggestion(for: value, in: set, previous: set.exercise.flatMap { previousSet(for: set, in: $0) })
    }

    /// An exact target comes first unless the advice asks for more, then the advice, then the last performance,
    /// then the set above in this workout.
    func suggestion(for value: SetEntryValue, in set: WorkoutSet, previous: LoggedSetValues?) -> Double? {
        guard !set.wasDeleted else { return nil }
        let advised = advised(value, in: set)
        // On a lighter day, or with numbers typed in the routine, the advice can ask for fewer reps than an exact target.
        let comesFirst = set.exercise.flatMap { readings[$0.id] }?.comesFirst == true
        if value == .reps, !(comesFirst && advised != nil),
           let lower = set.targetRepsLower, lower == set.targetRepsUpper { return max(Double(lower), advised ?? 0) }
        if let advised { return advised }
        if let previous { return previous[value] }
        let above = set.exercise?.orderedSets.last {
            $0.sortIndex < set.sortIndex && $0.kind != .warmUp && value.stored(in: $0) != nil
        }
        if let above { return value.stored(in: above) }
        return value == .reps ? (set.targetRepsLower ?? set.targetRepsUpper).map(Double.init) : nil
    }

    /// What the advice puts in a set.
    private func advised(_ value: SetEntryValue, in set: WorkoutSet) -> Double? {
        guard let exercise = set.exercise,
              let advice = readings[exercise.id]?.values(for: set, in: exercise) else { return nil }
        switch value {
        case .weight: return advice.weightKilograms
        case .reps: return advice.reps.map(Double.init)
        case .duration, .distance: return nil
        }
    }

    // MARK: Adjusting

    /// Makes today's workout lighter, shorter or both. `false` and `nil` put everything back.
    func adjust(isLighter: Bool, minutes: Int?) {
        guard session.active === workout else { return }
        flush()
        let before = setCount
        let takenBefore = adjustment == nil ? 0 : setsTakenOut
        guard perform({ try session.adjust(isLighter: isLighter, minutes: minutes) }) else { return }
        // Sets and whole exercises may have come or gone.
        loadHistory()
        setsTakenOut = adjustment == nil ? nil : takenBefore.map { max(0, $0 + before - setCount) }
    }

    /// Nothing has been ticked, typed or changed, and no field is in use.
    var isUntouched: Bool {
        !hasChangedAnything && focused == nil && adjustment == nil && !workout.wasDeleted
            && workout.completedSets.isEmpty
    }

    private var setCount: Int { workout.orderedExercises.reduce(0) { $0 + $1.orderedSets.count } }

    // MARK: Steadiness

    func asksIfSteady(_ exercise: WorkoutExercise) -> Bool {
        readings[exercise.id]?.asksIfSteady(exercise) ?? false
    }

    func setSteady(_ isSteady: Bool, for exercise: WorkoutExercise) {
        if perform({ try session.setSteady(isSteady, for: exercise) }) { steady[exercise.id] = isSteady }
    }

    /// Forgets answers that no longer apply, for example after a set was unticked.
    func removeOutdatedAnswers() {
        guard !steady.isEmpty, !workout.wasDeleted else { return }
        for exercise in workout.orderedExercises where steady[exercise.id] != nil {
            guard let reading = readings[exercise.id], !reading.asksIfSteady(exercise) else { continue }
            if attempt({ try session.setSteady(nil, for: exercise) }) { steady[exercise.id] = nil }
        }
    }

    private func refreshRecords() {
        let new = WorkoutRecordBook.broken(in: workout, earlier: earlierRecords)
        if new != records { records = new }
    }

    // MARK: Changes

    /// Makes a change and shows any error.
    /// - Returns: whether the change was made. A failed save counts, because the store keeps the change and tries again.
    @discardableResult
    private func attempt(_ change: () throws -> Void) -> Bool {
        hasChangedAnything = true
        let hadSeenAll = seenPlanChanges == session.planChanges
        defer { if hadSeenAll { seenPlanChanges = session.planChanges } }
        do {
            try change()
            return true
        } catch {
            self.error = error
            return error is SaveError
        }
    }

    /// Saves typed values first, then makes the changes and brings everything shown up to date.
    @discardableResult
    private func perform(_ change: () throws -> Void, then next: () throws -> Void = {}) -> Bool {
        flush()
        let isDone = attempt(change) && attempt(next)
        if let focused {
            let stored = storedText(for: focused)
            if stored != draft { draft = stored }
        }
        removeOutdatedAnswers()
        refreshRecords()
        return isDone
    }

    /// Ticks or unticks a set. Empty fields take their suggestions.
    /// - Returns: the field to fill in first, when there is nothing to log yet.
    func toggle(_ set: WorkoutSet, in exercise: WorkoutExercise) -> WorkoutEntryField? {
        if set.isCompleted {
            perform { try session.setCompleted(false, set) }
            show(set)
            return nil
        }
        flush()
        let definition = library.definition(for: exercise)
        let values = SetEntryValue.shown(for: definition.tracking)
        let filled = values.map { ($0, $0.stored(in: set) ?? suggestion(for: $0, in: set)) }
        // Weight alone, or nothing at all, is not a finished set.
        guard filled.contains(where: { $0.0 != .weight && $0.1 != nil }) else {
            return values.first { $0 != .weight }.map { .set(set.id, $0) }
        }
        let saved = perform {
            try session.edit(workout) { _ in
                for (value, number) in filled where value.stored(in: set) == nil { value.store(number, in: set) }
                set.completedAt = .now
            }
        }
        guard saved else { return nil }
        completions += 1
        chosenSetID = nil
        lastCompletedID = set.id
        if settings.startsRestAutomatically, partnerWithoutRest(after: set) == nil {
            restTimer.start(seconds: library.restSeconds(for: exercise.exerciseID) ?? settings.defaultRestSeconds)
        }
        if let kinds = records[set.id] {
            announcement = RecordAnnouncement(exerciseName: definition.name, kinds: kinds)
        }
        return nil
    }

    func copyPrevious(_ values: LoggedSetValues, to set: WorkoutSet, style: TrackingStyle) {
        perform {
            try session.edit(workout) { _ in
                for value in SetEntryValue.shown(for: style) { value.store(values[value], in: set) }
            }
        }
    }

    func setKind(_ kind: SetKind, of set: WorkoutSet) {
        perform { try session.edit(workout) { _ in set.kind = kind } }
    }

    func setRPE(_ rpe: Double?, of set: WorkoutSet) {
        perform { try session.edit(workout) { _ in set.rpe = rpe } }
    }

    /// Adds a set and shows it.
    func addSet(to exercise: WorkoutExercise) {
        perform { try session.addSet(to: exercise) }
        show(exercise)
    }

    /// The set ticked last, also when that happened on the watch or before a relaunch.
    var lastCompletedSet: WorkoutSet? {
        if let lastCompletedID, let set = set(withID: lastCompletedID), set.isCompleted { return set }
        return workout.completedSets.max { ($0.completedAt ?? .distantPast) < ($1.completedAt ?? .distantPast) }
    }

    /// The numbers a set has, or would be logged with.
    func values(of set: WorkoutSet) -> LoggedSetValues {
        LoggedSetValues(isWarmUp: set.kind == .warmUp) { value in
            number(value, of: set) ?? (set.isCompleted ? nil : suggestion(for: value, in: set))
        }
    }

    /// Whether deleting the set would lose anything, including what is being typed.
    func hasContent(_ set: WorkoutSet) -> Bool {
        flush()
        return set.isCompleted || [SetEntryValue.weight, .reps, .duration, .distance].contains { $0.stored(in: set) != nil }
    }

    /// Removes a set and stays with its exercise.
    func remove(_ set: WorkoutSet) {
        let exercise = currentSet === set ? set.exercise : nil
        perform { try session.remove(set) }
        if let exercise, !exercise.wasDeleted { show(exercise) }
    }

    func add(_ definitions: [ExerciseDefinition]) {
        flush()
        for definition in definitions {
            attempt { try session.addExercise(definition, to: workout) }
            attempt { try loadHistory(for: definition.id) }
        }
        refreshRecords()
    }

    /// Swaps the exercise of a section for another, after the user chose to avoid it.
    func replaceExercise(_ id: WorkoutExercise.ID, with definition: ExerciseDefinition) {
        guard let exercise = workout.orderedExercises.first(where: { $0.id == id }) else { return }
        perform { try session.replaceExercise(exercise, with: definition) }
        loadHistory()
    }

    func remove(_ exercise: WorkoutExercise) {
        perform({ try session.remove(exercise) }, then: repairSupersets)
    }

    /// Puts the exercises that are still to come in this order, after the others.
    func reorder(_ upNext: [WorkoutExercise.ID]) {
        perform({ try session.reorderExercises(in: workout, to: upNext) }, then: repairSupersets)
    }

    func joinWithNext(_ exercise: WorkoutExercise) {
        perform {
            try session.edit(workout) { WorkoutSupersets.joinWithNext(exercise, in: $0.orderedExercises) }
        }
    }

    func leaveSuperset(_ exercise: WorkoutExercise) {
        perform {
            try session.edit(workout) {
                exercise.supersetID = nil
                WorkoutSupersets.repair($0.orderedExercises)
            }
        }
    }

    private func repairSupersets() throws {
        guard workout.orderedExercises.contains(where: { $0.supersetID != nil }) else { return }
        try session.edit(workout) { WorkoutSupersets.repair($0.orderedExercises) }
    }

    func restSeconds(for exercise: WorkoutExercise) -> Double? { library.restSeconds(for: exercise.exerciseID) }

    func setRestSeconds(_ seconds: Double?, for exercise: WorkoutExercise) {
        perform { try library.setRestSeconds(seconds, for: exercise.exerciseID) }
    }

    // MARK: Ending

    var unfinishedSetCount: Int {
        workout.orderedExercises.reduce(0) { $0 + $1.orderedSets.count { !$0.isCompleted } }
    }

    var canFinish: Bool { workout.orderedExercises.contains { $0.orderedSets.contains(where: \.isCompleted) } }

    /// - Returns: the summary, or `nil` if the workout could not be finished.
    func finish() -> FinishedWorkoutSummary? {
        flush()
        removeOutdatedAnswers()
        let broken = records
        error = nil // finishing saves anything that failed before
        guard attempt({ try session.finish() }) else { return nil }
        return FinishedWorkoutSummary(workout, broken: broken, library: library, saveError: error as? SaveError)
    }

    /// Deletes the workout and anything typed but not saved.
    /// - Returns: an error to show elsewhere, because this screen closes even if the deletion is not saved yet.
    func discard() -> (any Error)? {
        saveTask?.cancel()
        pending = [:]
        stepped = [:]
        do {
            try session.discard()
            return nil
        } catch {
            return error
        }
    }
}
