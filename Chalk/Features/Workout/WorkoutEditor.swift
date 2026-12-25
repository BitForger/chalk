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
    private var previous: [String: [LoggedSetValues]] = [:]
    /// Advice for the exercises of a workout from a plan, by workout exercise ID. Read from history only,
    /// so nothing on screen changes while sets are being logged.
    private(set) var readings: [UUID: ProgressionReader.Reading] = [:]
    /// Only a workout from a plan has advice, so only it can be made lighter or shorter.
    private(set) var isFromPlan = false
    /// How today's workout was adjusted, or `nil` when it is as planned.
    private(set) var adjustment: SessionAdjustment?
    /// Sets the adjustment took out. `nil` when that is not known, as after a relaunch.
    private(set) var setsTakenOut: Int?
    /// Answers to "Did that feel steady?", by workout exercise ID.
    private(set) var steady: [UUID: Bool] = [:]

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

    /// The minus and plus buttons above the keyboard. An empty field starts from its suggestion.
    func step(up: Bool) {
        guard let focused, let value = focused.setValue, let set = set(for: focused) else { return }
        let current = if case .number(let number, _) = pending[focused] { number } else { value.stored(in: set) }
        let number = format.stepped(current ?? suggestion(for: value, in: set), for: value, up: up)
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
            workout.exercises?.first { $0.id == id }?.notes = text
        case (.set, .number(let number, let value)):
            if let set = set(for: field) { value.store(number, in: set) }
        default: break
        }
    }

    private func set(for field: WorkoutEntryField) -> WorkoutSet? {
        guard let id = field.setID else { return nil }
        for exercise in workout.orderedExercises {
            if let set = exercise.sets?.first(where: { $0.id == id }) { return set }
        }
        return nil
    }

    private func storedText(for field: WorkoutEntryField) -> String {
        switch field {
        case .title: workout.title
        case .notes: workout.notes
        case .exerciseNotes(let id): workout.exercises?.first { $0.id == id }?.notes ?? ""
        case .set(_, let value): set(for: field).map { format.text(value.stored(in: $0), for: value) } ?? ""
        }
    }

    // MARK: Moving between fields

    /// The field after the focused one, skipping sets that are already done.
    var nextField: WorkoutEntryField? {
        guard let focused, let setID = focused.setID else { return nil }
        let fields = workout.orderedExercises.flatMap { exercise in
            let values = SetEntryValue.shown(for: library.definition(for: exercise).tracking)
            return exercise.orderedSets
                .filter { !$0.isCompleted || $0.id == setID }
                .flatMap { set in values.map { WorkoutEntryField.set(set.id, $0) } }
        }
        guard let index = fields.firstIndex(of: focused), index + 1 < fields.count else { return nil }
        return fields[index + 1]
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

    /// The weight the plate row shows: that of the next set to do, or of the last one once all are done.
    /// Follows what is being typed into that set.
    func plateKilograms(for exercise: WorkoutExercise) -> Double? {
        let sets = exercise.orderedSets
        guard let set = sets.first(where: { !$0.isCompleted }) ?? sets.last else { return nil }
        if focused == .set(set.id, .weight) {
            switch format.parse(draft, for: .weight) {
            case .number(let kilograms): return kilograms
            case .empty: return suggestion(for: .weight, in: set)
            case .invalid: break
            }
        }
        return set.weightKilograms ?? suggestion(for: .weight, in: set)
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
        let reader = ProgressionReader(context: session.context, steps: settings.weightSteps)
        readings = [:]
        for exercise in workout.orderedExercises {
            readings[exercise.id] = try reader.reading(for: exercise, definition: library.definition(for: exercise))
        }
        steady = try WorkoutHistory(context: session.context).steadiness(for: workout.orderedExercises.map(\.id))
        adjustment = try session.adjustment(of: workout)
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

    /// The number shown in grey in an empty field, and used if the set is ticked without typing one.
    func suggestion(for value: SetEntryValue, in set: WorkoutSet) -> Double? {
        guard !set.wasDeleted else { return nil }
        return suggestion(for: value, in: set, previous: set.exercise.flatMap { previousSet(for: set, in: $0) })
    }

    /// An exact target comes first, then the plan's advice, then the last performance, then the set above
    /// in this workout.
    func suggestion(for value: SetEntryValue, in set: WorkoutSet, previous: LoggedSetValues?) -> Double? {
        guard !set.wasDeleted else { return nil }
        let advised = advised(value, in: set)
        // On a lighter day the advice asks for fewer reps than an exact target does.
        let isLighter = set.exercise.flatMap { readings[$0.id] }?.isLighter == true
        if value == .reps, !(isLighter && advised != nil),
           let lower = set.targetRepsLower, lower == set.targetRepsUpper { return Double(lower) }
        if let advised { return advised }
        if let previous { return previous[value] }
        let above = set.exercise?.orderedSets.last {
            $0.sortIndex < set.sortIndex && $0.kind != .warmUp && value.stored(in: $0) != nil
        }
        if let above { return value.stored(in: above) }
        return value == .reps ? (set.targetRepsLower ?? set.targetRepsUpper).map(Double.init) : nil
    }

    /// What the plan's advice puts in a set.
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
        if settings.startsRestAutomatically {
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

    func addSet(to exercise: WorkoutExercise) {
        perform { try session.addSet(to: exercise) }
    }

    /// Whether deleting the set would lose anything, including what is being typed.
    func hasContent(_ set: WorkoutSet) -> Bool {
        flush()
        return set.isCompleted || [SetEntryValue.weight, .reps, .duration, .distance].contains { $0.stored(in: set) != nil }
    }

    func remove(_ set: WorkoutSet) {
        perform { try session.remove(set) }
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

    func moveExercises(from offsets: IndexSet, to destination: Int) {
        perform({ try session.moveExercises(in: workout, from: offsets, to: destination) }, then: repairSupersets)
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
        guard workout.exercises?.contains(where: { $0.supersetID != nil }) == true else { return }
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
        do {
            try session.discard()
            return nil
        } catch {
            return error
        }
    }
}
