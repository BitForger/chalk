import Foundation
import Observation

public enum Appearance: String, Sendable, CaseIterable, Identifiable {
    case system, light, dark
    public var id: Self { self }
}

/// What plays when rest is over.
public enum RestSound: String, Sendable, CaseIterable, Identifiable {
    case chime, knock
    public var id: Self { self }
}

/// User settings, kept in the app group so widgets can read them.
@MainActor @Observable
public final class AppSettings {
    @ObservationIgnored private let defaults: UserDefaults

    public var weightUnit: WeightUnit { didSet { defaults.set(weightUnit.rawValue, forKey: Key.weightUnit) } }
    public var defaultRestSeconds: Double { didSet { defaults.set(defaultRestSeconds, forKey: Key.rest) } }
    public var startsRestAutomatically: Bool { didSet { defaults.set(startsRestAutomatically, forKey: Key.autoRest) } }
    public var restSound: RestSound { didSet { defaults.set(restSound.rawValue, forKey: Key.restSound) } }
    public var keepsScreenAwake: Bool { didSet { defaults.set(keepsScreenAwake, forKey: Key.awake) } }
    /// Whether a routine's numbers go up after each workout. Off shows last time's.
    public var raisesTargets: Bool { didSet { defaults.set(raisesTargets, forKey: Key.raises) } }
    public var savesToHealth: Bool { didSet { defaults.set(savesToHealth, forKey: Key.health) } }
    /// Off until the user turns on suggestions from Cycle Tracking.
    public var usesCycleData: Bool { didSet { defaults.set(usesCycleData, forKey: Key.cycle) } }
    public var usesWatch: Bool { didSet { defaults.set(usesWatch, forKey: Key.watch) } }
    public var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: Key.appearance) } }
    public var hasFinishedOnboarding: Bool { didSet { defaults.set(hasFinishedOnboarding, forKey: Key.onboarding) } }
    /// Whether History opens as a month instead of a timeline.
    public var showsHistoryAsMonth: Bool { didSet { defaults.set(showsHistoryAsMonth, forKey: Key.historyMonth) } }
    /// Exercises followed on Progress, in display order.
    public var pinnedExerciseIDs: [String] { didSet { defaults.set(pinnedExerciseIDs, forKey: Key.pinned) } }
    /// Whether the user wants their data in iCloud. Read at launch, so a change takes effect at the next one.
    public var syncsWithICloud: Bool { didSet { defaults.set(syncsWithICloud, forKey: Key.sync) } }
    /// Set once `ChalkStore.stampDates` has run on this device's store, and never cleared.
    public var hasStampedDates: Bool { didSet { defaults.set(hasStampedDates, forKey: Key.stamped) } }
    /// The version of the store that was last made ready to sync. 0 before the first time.
    public var preparedSyncVersion: Int { didSet { defaults.set(preparedSyncVersion, forKey: Key.prepared) } }

    /// The weight steps for the current unit.
    public var weightSteps: WeightSteps {
        get { weightUnit == .kilograms ? kilogramSteps : poundSteps }
        set {
            let steps = newValue.repaired
            if steps.unit == .kilograms { kilogramSteps = steps } else { poundSteps = steps }
            defaults.set(try? JSONEncoder().encode(steps), forKey: Key.steps(steps.unit))
        }
    }
    private var kilogramSteps: WeightSteps
    private var poundSteps: WeightSteps

    public init(defaults: UserDefaults? = UserDefaults(suiteName: ChalkStore.appGroup)) {
        let defaults = defaults ?? .standard
        self.defaults = defaults
        weightUnit = defaults.string(forKey: Key.weightUnit).flatMap(WeightUnit.init) ?? .preferred()
        defaultRestSeconds = defaults.object(forKey: Key.rest) as? Double ?? 120
        startsRestAutomatically = defaults.object(forKey: Key.autoRest) as? Bool ?? true
        restSound = defaults.string(forKey: Key.restSound).flatMap(RestSound.init) ?? .chime
        keepsScreenAwake = defaults.bool(forKey: Key.awake)
        raisesTargets = defaults.object(forKey: Key.raises) as? Bool ?? true
        savesToHealth = defaults.bool(forKey: Key.health)
        usesCycleData = defaults.bool(forKey: Key.cycle)
        usesWatch = defaults.bool(forKey: Key.watch)
        appearance = defaults.string(forKey: Key.appearance).flatMap(Appearance.init) ?? .system
        hasFinishedOnboarding = defaults.bool(forKey: Key.onboarding)
        showsHistoryAsMonth = defaults.bool(forKey: Key.historyMonth)
        pinnedExerciseIDs = defaults.stringArray(forKey: Key.pinned) ?? []
        syncsWithICloud = defaults.bool(forKey: Key.sync)
        hasStampedDates = defaults.bool(forKey: Key.stamped)
        preparedSyncVersion = defaults.integer(forKey: Key.prepared)
        kilogramSteps = Self.steps(.kilograms, in: defaults)
        poundSteps = Self.steps(.pounds, in: defaults)
    }

    private static func steps(_ unit: WeightUnit, in defaults: UserDefaults) -> WeightSteps {
        let stored = defaults.data(forKey: Key.steps(unit))
            .flatMap { try? JSONDecoder().decode(WeightSteps.self, from: $0) }
        guard let stored, stored.unit == unit else { return WeightSteps(unit: unit) }
        return stored.repaired
    }

    private enum Key {
        static let weightUnit = "weightUnit"
        static let rest = "defaultRestSeconds"
        static let autoRest = "startsRestAutomatically"
        static let restSound = "restSound"
        static let awake = "keepsScreenAwake"
        static let raises = "raisesTargets"
        static let health = "savesToHealth"
        static let watch = "usesWatch"
        static let cycle = "usesCycleData"
        static let appearance = "appearance"
        static let onboarding = "hasFinishedOnboarding"
        static let historyMonth = "showsHistoryAsMonth"
        static let pinned = "pinnedExerciseIDs"
        static let sync = "syncsWithICloud"
        static let stamped = "hasStampedDates"
        static let prepared = "preparedSyncVersion"
        static func steps(_ unit: WeightUnit) -> String { "weightSteps.\(unit.rawValue)" }
    }
}
