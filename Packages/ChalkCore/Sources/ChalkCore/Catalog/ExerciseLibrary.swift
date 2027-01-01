import Foundation
import Observation
import SwiftData

/// Built-in and custom exercises together with the user's preferences.
/// Make every change to custom exercises and preferences here, so all screens stay current.
@MainActor @Observable
public final class ExerciseLibrary {
    /// Every exercise including hidden ones, sorted by name.
    public private(set) var all: [ExerciseDefinition] = []
    private var byID: [String: ExerciseDefinition] = [:]
    private var preferences: [String: ExercisePreference] = [:]
    /// Exercises the user does not want suggested.
    public private(set) var avoidedIDs: Set<String> = []

    @ObservationIgnored private var context: ModelContext
    @ObservationIgnored private let catalog: ExerciseCatalog

    @ObservationIgnored private let save: (ModelContext) throws -> Void

    public convenience init(context: ModelContext, catalog: ExerciseCatalog = .bundled) throws {
        try self.init(context: context, catalog: catalog) { try $0.save() }
    }

    /// Tests pass their own `save` to make it fail.
    init(
        context: ModelContext, catalog: ExerciseCatalog = .bundled, save: @escaping (ModelContext) throws -> Void
    ) throws {
        self.context = context
        self.save = save
        self.catalog = catalog
        try reload()
    }

    /// Call after changing the store behind the library's back, for example after an import.
    public func reload() throws {
        let custom = try context.fetch(FetchDescriptor<CustomExercise>()).map(ExerciseDefinition.init)
        all = (catalog.exercises + custom).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let stored = try context.fetch(FetchDescriptor<ExercisePreference>(sortBy: [SortDescriptor(\.updatedAt)]))
        preferences = Dictionary(stored.map { ($0.exerciseID, $0) }, uniquingKeysWith: { _, newest in newest })
        avoidedIDs = Set(try context.fetch(FetchDescriptor<AvoidedExercise>()).map(\.exerciseID))
    }

    /// Carries on with the same data in a container that was opened anew. Nothing may be unsaved.
    public func move(to container: ModelContainer) throws {
        let old = context
        context = container.mainContext
        do { try reload() } catch {
            context = old
            throw error
        }
    }

    public var visible: [ExerciseDefinition] { all.filter { !isHidden($0.id) } }

    public func definition(for id: String) -> ExerciseDefinition? { byID[id] }

    /// The definition, or a stand-in carrying the logged name when the exercise has been deleted.
    public func definition(for logged: WorkoutExercise) -> ExerciseDefinition {
        byID[logged.exerciseID]
            ?? ExerciseDefinition(id: logged.exerciseID, name: logged.exerciseName, isCustom: true)
    }

    /// Visible exercises with a name matching every word of `query`, in any order, and the given filters.
    public func search(
        _ query: String, muscle: Muscle? = nil, equipment: Equipment? = nil, favoritesOnly: Bool = false
    ) -> [ExerciseDefinition] {
        let words = query.split(whereSeparator: \.isWhitespace)
        return visible.filter { exercise in
            (muscle.map(exercise.primaryMuscles.contains) ?? true)
                && (equipment.map { $0 == exercise.equipment } ?? true)
                && (!favoritesOnly || isFavorite(exercise.id))
                && exercise.allNames.contains { name in words.allSatisfy { name.localizedStandardContains($0) } }
        }
    }

    // MARK: Preferences

    public func isFavorite(_ id: String) -> Bool { preferences[id]?.isFavorite ?? false }
    public func isHidden(_ id: String) -> Bool { preferences[id]?.isHidden ?? false }
    public func restSeconds(for id: String) -> Double? { preferences[id]?.restSeconds }
    public func note(for id: String) -> String { preferences[id]?.note ?? "" }

    public func setFavorite(_ value: Bool, for id: String) throws { try update(id) { $0.isFavorite = value } }
    public func setHidden(_ value: Bool, for id: String) throws { try update(id) { $0.isHidden = value } }
    public func setRestSeconds(_ value: Double?, for id: String) throws { try update(id) { $0.restSeconds = value } }
    public func setNote(_ value: String, for id: String) throws { try update(id) { $0.note = value } }

    private func update(_ id: String, _ change: (ExercisePreference) -> Void) throws {
        // Read anew, not taken from `preferences`: sync may have deleted, changed or replaced that one.
        let stored = try context.fetch(FetchDescriptor<ExercisePreference>(predicate: #Predicate { $0.exerciseID == id }))
        let preference = stored.max { $0.updatedAt < $1.updatedAt } ?? ExercisePreference(exerciseID: id)
        if preference.modelContext == nil { context.insert(preference) }
        change(preference)
        preference.updatedAt = .now
        preferences[id] = preference
        try commit()
    }

    // MARK: Avoiding

    public func isAvoided(_ id: String) -> Bool { avoidedIDs.contains(id) }

    public func setAvoided(_ avoided: Bool, for id: String) throws {
        let stored = try context.fetch(FetchDescriptor<AvoidedExercise>(predicate: #Predicate { $0.exerciseID == id }))
        if avoided {
            if stored.isEmpty { context.insert(AvoidedExercise(exerciseID: id)) }
            avoidedIDs.insert(id)
        } else {
            // All of them, since sync may have made more than one.
            stored.forEach(context.delete)
            avoidedIDs.remove(id)
        }
        try commit()
    }

    // MARK: Custom exercises

    /// Creates or updates a custom exercise. Pass the ID of an existing one to update it.
    @discardableResult
    public func saveCustom(_ definition: ExerciseDefinition) throws -> ExerciseDefinition {
        let existing = try customModel(definition.id)
        let model = existing ?? CustomExercise(name: definition.name)
        if existing == nil { context.insert(model) }
        model.name = definition.name.trimmingCharacters(in: .whitespacesAndNewlines)
        model.primaryMusclesRaw = definition.primaryMuscles.map(\.rawValue)
        model.secondaryMusclesRaw = definition.secondaryMuscles.map(\.rawValue)
        model.equipmentRaw = definition.equipment.rawValue
        model.trackingRaw = definition.tracking.rawValue
        model.instructions = definition.instructions.joined(separator: "\n")
        do {
            try commit()
        } catch {
            // Without this, trying again would create the exercise twice.
            if existing == nil { context.delete(model) }
            try reload()
            throw existing == nil ? NotCreatedError() : error
        }
        try reload()
        return byID[model.exerciseID] ?? definition
    }

    /// Adds an exercise that came with a received plan. Unlike `saveCustom` it keeps the ID, so that receiving
    /// it again finds it. Does nothing if the ID is here already: the user's own version is never overwritten.
    public func addCustom(_ definition: ExerciseDefinition) throws {
        guard definition.id.hasPrefix("custom."), try customModel(definition.id) == nil else { return }
        let model = CustomExercise(name: definition.name.trimmingCharacters(in: .whitespacesAndNewlines))
        model.exerciseID = definition.id
        model.primaryMusclesRaw = definition.primaryMuscles.map(\.rawValue)
        model.secondaryMusclesRaw = definition.secondaryMuscles.map(\.rawValue)
        model.equipmentRaw = definition.equipment.rawValue
        model.trackingRaw = definition.tracking.rawValue
        model.instructions = definition.instructions.joined(separator: "\n")
        context.insert(model)
        do {
            try commit()
        } catch {
            context.delete(model)
            try reload()
            throw NotCreatedError()
        }
        try reload()
    }

    /// Deletes the exercise only. Workouts that used it keep their sets and its name.
    public func deleteCustom(_ id: String) throws {
        guard let model = try customModel(id) else { return }
        context.delete(model)
        let result = Result { try commit() }
        try reload()
        try result.get()
    }

    private func customModel(_ id: String) throws -> CustomExercise? {
        var descriptor = FetchDescriptor<CustomExercise>(predicate: #Predicate { $0.exerciseID == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    /// Saves. A change that cannot be saved stays in memory; see `WorkoutSessionStore` for why.
    private func commit() throws {
        do { try save(context) } catch { throw SaveError(underlying: error) }
    }
}
