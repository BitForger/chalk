import Foundation

/// Reads workout exports from Strong, Hevy and Fitbod. The columns decide which app wrote the file.
///
/// Strong has used three layouts, separated by commas or semicolons:
/// - `Date, Workout Name, Duration, Exercise Name, Set Order, Weight, Reps, Distance, Seconds, Notes, Workout Notes, RPE`.
///   Neither the weight nor the distance says its unit.
/// - The same with `Weight Unit`, `Distance Unit` and `Workout Duration` columns.
/// - `Workout #, Date, Workout Name, Duration (sec), Exercise Name, Set Order, Weight (kg), Reps, RPE,
///   Distance (meters), Seconds, Notes, Workout Notes`.
///
/// `Set Order` is a number, `W`, `D` or `F` for warm-up, drop and failure sets,
/// or marks a line that is not a set: `Rest Timer` or `Note`.
///
/// Hevy writes `title, start_time, end_time, description, exercise_title, superset_id, exercise_notes, set_index,
/// set_type, weight_kg, reps, distance_km, duration_seconds, rpe`, with `weight_lbs` and `distance_miles` for
/// people who use those units.
///
/// Fitbod writes `Date, Exercise, Reps, Weight(kg), Duration(s), Distance(m), Incline, Resistance, isWarmup, Note,
/// multiplier`. All sets of a workout have the time it started. Its name and end are not in the file. The weight is
/// that of one dumbbell, as in Chalk. `multiplier` is only for Fitbod's own totals (2 for a pair of dumbbells).
struct CSVWorkoutReader {
    /// Used where the file does not name its unit.
    var weightUnit: WeightUnit?
    var distanceUnit: DistanceUnit?
    var timeZone = TimeZone.current
    var locale = Locale.current

    func read(_ data: Data) throws -> ImportedHistory {
        let table = try CSVTable(data: data)
        guard let columns = Columns(header: table.header) else { throw TransferError.unknownColumns }
        var builder = Builder(columns: columns, reader: self, table: table)
        for row in table.rows { builder.add(row) }
        return builder.finish()
    }

    // MARK: Columns

    private struct Columns {
        let source: ImportSource
        let count: Int
        let date, exercise, reps: Int
        /// Fitbod has neither.
        var title, order: Int?
        var kind, end, duration, notes, workoutNotes, superset, seconds, rpe: Int?
        /// More than one if the file has a column for each unit.
        var weights: [(index: Int, unit: WeightUnit?)] = []
        var distances: [(index: Int, unit: DistanceUnit?)] = []
        var weightUnit, distanceUnit: Int?

        init?(header: [String]) {
            count = header.count
            let names = header.map { $0.lowercased() }
            func find(_ options: String...) -> Int? { options.lazy.compactMap { names.firstIndex(of: $0) }.first }

            if let date = find("start_time"), let title = find("title"), let exercise = find("exercise_title"),
               let order = find("set_index"), let reps = find("reps") {
                source = .hevy
                (self.date, self.title, self.exercise, self.order, self.reps) = (date, title, exercise, order, reps)
                end = find("end_time")
                notes = find("exercise_notes")
                workoutNotes = find("description")
                superset = find("superset_id")
                seconds = find("duration_seconds")
                rpe = find("rpe")
                kind = find("set_type")
                weights = [("weight_kg", WeightUnit.kilograms), ("weight_lbs", .pounds)]
                    .compactMap { name, unit in find(name).map { ($0, unit) } }
                distances = [("distance_km", DistanceUnit.kilometers), ("distance_miles", .miles)]
                    .compactMap { name, unit in find(name).map { ($0, unit) } }
            } else if let date = find("date"), let title = find("workout name"), let exercise = find("exercise name"),
                      let order = find("set order"), let reps = find("reps") {
                source = .strong
                (self.date, self.title, self.exercise, self.order, self.reps) = (date, title, exercise, order, reps)
                duration = find("duration", "workout duration", "duration (sec)")
                notes = find("notes")
                workoutNotes = find("workout notes")
                seconds = find("seconds")
                rpe = find("rpe")
                weightUnit = find("weight unit")
                distanceUnit = find("distance unit")
                for (index, name) in names.enumerated() {
                    if name == "weight" { weights.append((index, nil)) }
                    if name == "distance" { distances.append((index, nil)) }
                    if name.hasPrefix("weight ("), let unit = WeightUnit.labelled(Self.label(name)) { weights.append((index, unit)) }
                    if name.hasPrefix("distance ("), let unit = DistanceUnit(label: Self.label(name)) { distances.append((index, unit)) }
                }
            } else if let date = find("date"), let exercise = find("exercise"), let reps = find("reps"),
                      let warmUp = find("iswarmup") {
                source = .fitbod
                (self.date, self.exercise, self.reps) = (date, exercise, reps)
                kind = warmUp
                notes = find("note")
                seconds = find("duration(s)")
                weights = find("weight(kg)").map { [($0, .kilograms)] } ?? []
                distances = find("distance(m)").map { [($0, .meters)] } ?? []
            } else {
                return nil
            }
            // Without weights this is some other table, and importing it would lose them silently.
            guard !weights.isEmpty else { return nil }
        }

        private static func label(_ name: String) -> String {
            name.drop { $0 != "(" }.trimmingCharacters(in: CharacterSet(charactersIn: "() "))
        }
    }

    // MARK: Building

    private struct Unreadable: Error {}

    private struct Builder {
        let columns: Columns
        let reader: CSVWorkoutReader
        let commaIsDecimal: Bool
        let dates: CSVDateReader

        private struct Draft {
            var workout: ImportedWorkout
            var notes: [String] = []
            var entryNotes: [[String]] = []
            var lastOrder: Int?
            /// How many sets the current entry had after its last numbered one.
            var setsUpToNumber = 0
            var lastSuperset = ""
            var supersets: [String: UUID] = [:]
        }

        private var history: ImportedHistory
        private var drafts: [Draft] = []
        private var draftIndex: [String: Int] = [:]
        /// Notes from rows whose set was left out, by the workout's key in `draftIndex`.
        private var strayNotes: [String: [(exercise: String, note: String, workoutNote: String)]] = [:]
        private var titlesAtTime: [String: Int] = [:]
        private var dateCache: [String: CSVDateReader.Result?] = [:]
        private var exerciseKeys: Set<String> = []

        init(columns: Columns, reader: CSVWorkoutReader, table: CSVTable) {
            self.columns = columns
            self.reader = reader
            commaIsDecimal = table.delimiter != UInt8(ascii: ",")
            dates = CSVDateReader(timeZone: reader.timeZone, locale: reader.locale)
            history = ImportedHistory(source: columns.source)
        }

        mutating func add(_ row: CSVTable.Row) {
            guard row.fields.count >= columns.count,
                  row.fields[columns.count...].allSatisfy({ $0.trimmed.isEmpty })
            else { return skip(row, .wrongColumnCount) }
            func text(_ column: Int?) -> String { column.map { row.fields[$0].trimmed } ?? "" }

            let order = text(columns.order)
            if columns.source == .strong, ["rest timer", "rest"].contains(order.lowercased()) {
                return skipKeepingNotes(row, .restTimer, text)
            }
            guard let start = date(text(columns.date)) else { return skip(row, .unreadableDate) }
            let name = text(columns.exercise)
            guard !name.isEmpty else { return skip(row, .noExercise) }

            let isNote = columns.source == .strong && order.lowercased() == "note"
            var set = ImportedSet()
            if !isNote {
                do { set = try self.set(text) } catch { return skipKeepingNotes(row, .unreadableNumber, text) }
                guard set.reps != nil || set.durationSeconds != nil || set.distanceMeters != nil else {
                    return skipKeepingNotes(row, .noValues, text)
                }
                set.kind = kind(order: order, type: text(columns.kind))
            }

            let index = draft(start: start, title: text(columns.title), end: text(columns.end), duration: text(columns.duration))
            let superset = text(columns.superset)
            let number = Int(order)
            // The same exercise done twice in a row starts counting its sets again.
            let restarted = number.flatMap { number in drafts[index].lastOrder.map { number <= $0 } } ?? false
            if drafts[index].workout.entries.last?.exerciseKey != name || drafts[index].lastSuperset != superset || restarted {
                var entry = ImportedEntry(exerciseKey: name)
                if !superset.isEmpty {
                    let id = drafts[index].supersets[superset] ?? UUID()
                    drafts[index].supersets[superset] = id
                    entry.supersetID = id
                }
                if restarted { entry.sets = takeWarmUpsOfNextEntry(from: index) }
                drafts[index].workout.entries.append(entry)
                drafts[index].entryNotes.append([])
                drafts[index].lastSuperset = superset
                drafts[index].lastOrder = nil
                if exerciseKeys.insert(name).inserted {
                    history.exercises.append(ImportedExercise(id: name, name: name, customID: "custom.\(UUID().uuidString)"))
                }
            }
            let last = drafts[index].workout.entries.count - 1
            if !isNote { drafts[index].workout.entries[last].sets.append(set) }
            if let number {
                drafts[index].lastOrder = number
                drafts[index].setsUpToNumber = drafts[index].workout.entries[last].sets.count
            }
            Self.append(text(columns.notes), to: &drafts[index].entryNotes[drafts[index].entryNotes.count - 1])
            Self.append(text(columns.workoutNotes), to: &drafts[index].notes)
        }

        /// Strong does not number warm-ups. Only the next number tells that they opened a new round of the same exercise.
        private mutating func takeWarmUpsOfNextEntry(from index: Int) -> [ImportedSet] {
            let last = drafts[index].workout.entries.count - 1
            let sets = drafts[index].workout.entries[last].sets
            guard let first = sets[drafts[index].setsUpToNumber...].firstIndex(where: { $0.kind == .warmUp }) else { return [] }
            drafts[index].workout.entries[last].sets.removeSubrange(first...)
            return Array(sets[first...])
        }

        /// A note may be written only on the row of a set that is left out.
        private mutating func skipKeepingNotes(_ row: CSVTable.Row, _ reason: SkipReason, _ text: (Int?) -> String) {
            skip(row, reason)
            let (note, workoutNote) = (text(columns.notes), text(columns.workoutNotes))
            guard !(note.isEmpty && workoutNote.isEmpty), let start = date(text(columns.date)) else { return }
            strayNotes[Self.key(start, text(columns.title)), default: []].append((text(columns.exercise), note, workoutNote))
        }

        private mutating func addStrayNotes() {
            for (key, notes) in strayNotes {
                guard let index = draftIndex[key] else { continue }
                for (exercise, note, workoutNote) in notes {
                    Self.append(workoutNote, to: &drafts[index].notes)
                    if let entry = drafts[index].workout.entries.firstIndex(where: { $0.exerciseKey == exercise }) {
                        Self.append(note, to: &drafts[index].entryNotes[entry])
                    } else if !note.isEmpty {
                        Self.append(exercise.isEmpty ? note : "\(exercise): \(note)", to: &drafts[index].notes)
                    }
                }
            }
        }

        private static func key(_ start: CSVDateReader.Result, _ title: String) -> String { "\(start.key)\n\(title)" }

        mutating func finish() -> ImportedHistory {
            addStrayNotes()
            var history = history
            history.workouts = drafts.map { draft in
                var workout = draft.workout
                workout.notes = draft.notes.joined(separator: "\n")
                for index in workout.entries.indices {
                    workout.entries[index].notes = draft.entryNotes[index].joined(separator: "\n")
                }
                return workout
            }
            history.detectTracking()
            return history
        }

        private mutating func skip(_ row: CSVTable.Row, _ reason: SkipReason) {
            history.skipped[reason, default: []].append(row.line)
        }

        /// The apps repeat a note on several lines.
        private static func append(_ note: String, to notes: inout [String]) {
            if !note.isEmpty, !notes.contains(note) { notes.append(note) }
        }

        private mutating func date(_ text: String) -> CSVDateReader.Result? {
            if let known = dateCache[text] { return known }
            let result = dates.read(text)
            dateCache[text] = result
            return result
        }

        private mutating func draft(start: CSVDateReader.Result, title: String, end: String, duration: String) -> Int {
            let key = Self.key(start, title)
            if let index = draftIndex[key] { return index }
            // The title is left out of the ID, so renaming a workout in the other app does not bring it in again.
            let count = titlesAtTime[start.key, default: 0] + 1
            titlesAtTime[start.key] = count
            let ended = date(end)?.date ?? start.date.addingTimeInterval(Self.seconds(duration))
            draftIndex[key] = drafts.count
            drafts.append(Draft(workout: ImportedWorkout(
                importID: "\(columns.source.rawValue):\(start.key)" + (count == 1 ? "" : "#\(count)"),
                title: title, notes: "", startedAt: start.date, endedAt: max(start.date, ended), entries: [])))
            return drafts.count - 1
        }

        /// Reads `1h 14m`, `20m 15s` and plain seconds. Zero if it can't be read.
        private static func seconds(_ text: String) -> TimeInterval {
            if let seconds = Double(text), seconds.isFinite { return max(0, seconds) }
            var total = 0.0
            for match in text.lowercased().matches(of: /(\d+)\s*(h|m|s)/) {
                total += (Double(match.1) ?? 0) * (match.2 == "h" ? 3600 : match.2 == "m" ? 60 : 1)
            }
            return total
        }

        private func kind(order: String, type: String) -> SetKind {
            switch columns.source == .strong ? order.lowercased() : type.lowercased() {
            // Fitbod only says whether a set is a warm-up.
            case "w", "warmup", "true": .warmUp
            case "d", "dropset": .drop
            case "f", "failure": .failure
            default: .working
            }
        }

        private mutating func set(_ text: (Int?) -> String) throws -> ImportedSet {
            func number(_ column: Int?) throws -> Double? {
                let text = text(column)
                if text.isEmpty { return nil }
                guard let value = CSVTable.number(text, commaIsDecimal: commaIsDecimal) else { throw Unreadable() }
                return value
            }
            /// The apps write zero for "nothing entered".
            func positive(_ column: Int?) throws -> Double? {
                guard let value = try number(column), value != 0 else { return nil }
                guard value > 0 else { throw Unreadable() }
                return value
            }

            var set = ImportedSet()
            for (column, unit) in columns.weights {
                guard let value = try number(column) else { continue }
                if set.weightKilograms ?? 0 != 0 { break }
                let label = text(columns.weightUnit)
                guard let known = unit ?? WeightUnit.labelled(label) else {
                    guard label.isEmpty else { throw Unreadable() }
                    if value != 0 { history.needsWeightUnit = true }
                    set.weightKilograms = (reader.weightUnit ?? .kilograms).kilograms(from: value)
                    continue
                }
                set.weightKilograms = known.kilograms(from: value)
            }
            for (column, unit) in columns.distances {
                guard let value = try positive(column) else { continue }
                if set.distanceMeters != nil { break }
                let label = text(columns.distanceUnit)
                guard let known = unit ?? DistanceUnit(label: label) else {
                    guard label.isEmpty else { throw Unreadable() }
                    history.needsDistanceUnit = true
                    set.distanceMeters = value * (reader.distanceUnit ?? .kilometers).meters
                    continue
                }
                set.distanceMeters = value * known.meters
            }
            set.durationSeconds = try positive(columns.seconds)
            if let reps = try number(columns.reps) {
                guard let whole = Int(exactly: reps), whole >= 0 else { throw Unreadable() }
                // Zero reps means a failed lift if there was weight on the bar, and nothing otherwise.
                let isFailedLift = set.weightKilograms ?? 0 > 0 && set.durationSeconds == nil && set.distanceMeters == nil
                if whole > 0 || isFailedLift { set.reps = whole }
            }
            if let rpe = try number(columns.rpe), (1...10).contains(rpe) { set.rpe = rpe }
            return set
        }
    }
}

extension WeightUnit {
    // Not an initializer, because that would make `flatMap(WeightUnit.init)` ambiguous.
    static func labelled(_ label: String) -> WeightUnit? {
        switch label.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". ")) {
        case "kg", "kgs", "kilograms": .kilograms
        case "lb", "lbs", "pounds": .pounds
        default: nil
        }
    }
}
