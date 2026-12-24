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
    public var savesToHealth: Bool { didSet { defaults.set(savesToHealth, forKey: Key.health) } }
    public var usesWatch: Bool { didSet { defaults.set(usesWatch, forKey: Key.watch) } }
    public var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: Key.appearance) } }
    public var hasFinishedOnboarding: Bool { didSet { defaults.set(hasFinishedOnboarding, forKey: Key.onboarding) } }
    /// Exercises charted on Home, in display order.
    public var pinnedExerciseIDs: [String] { didSet { defaults.set(pinnedExerciseIDs, forKey: Key.pinned) } }

    public init(defaults: UserDefaults? = UserDefaults(suiteName: ChalkStore.appGroup)) {
        let defaults = defaults ?? .standard
        self.defaults = defaults
        weightUnit = defaults.string(forKey: Key.weightUnit).flatMap(WeightUnit.init) ?? .preferred()
        defaultRestSeconds = defaults.object(forKey: Key.rest) as? Double ?? 120
        startsRestAutomatically = defaults.object(forKey: Key.autoRest) as? Bool ?? true
        restSound = defaults.string(forKey: Key.restSound).flatMap(RestSound.init) ?? .chime
        keepsScreenAwake = defaults.bool(forKey: Key.awake)
        savesToHealth = defaults.bool(forKey: Key.health)
        usesWatch = defaults.bool(forKey: Key.watch)
        appearance = defaults.string(forKey: Key.appearance).flatMap(Appearance.init) ?? .system
        hasFinishedOnboarding = defaults.bool(forKey: Key.onboarding)
        pinnedExerciseIDs = defaults.stringArray(forKey: Key.pinned) ?? []
    }

    private enum Key {
        static let weightUnit = "weightUnit"
        static let rest = "defaultRestSeconds"
        static let autoRest = "startsRestAutomatically"
        static let restSound = "restSound"
        static let awake = "keepsScreenAwake"
        static let health = "savesToHealth"
        static let watch = "usesWatch"
        static let appearance = "appearance"
        static let onboarding = "hasFinishedOnboarding"
        static let pinned = "pinnedExerciseIDs"
    }
}
