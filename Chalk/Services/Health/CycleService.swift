import ChalkCore
import Foundation
import Observation

/// Optional cycle awareness. Every question is answered by reading Health again. Nothing read or
/// estimated is kept, cached, logged or sent anywhere.
@Observable
final class CycleService {
    private static let history: TimeInterval = 366 * 24 * 60 * 60

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let reader: any CycleReading
    @ObservationIgnored private let prompts: CyclePromptPolicy

    convenience init(settings: AppSettings, defaults: UserDefaults?) {
        self.init(settings: settings, reader: HealthKitCycleReader(), defaults: defaults)
    }

    /// `defaults` keeps only the prompt counters.
    init(settings: AppSettings, reader: any CycleReading, defaults: UserDefaults?) {
        self.settings = settings
        self.reader = reader
        prompts = CyclePromptPolicy(defaults: defaults)
    }

    var isOn: Bool { settings.usesCycleData }
    var isAvailable: Bool { reader.isAvailable }

    func turnOn() async throws {
        guard isAvailable else { return }
        try await reader.requestAccess()
        settings.usesCycleData = true
    }

    func turnOff() {
        settings.usesCycleData = false
        prompts.reset()
    }

    /// `.unknown` when off, or when Health is unavailable, locked or failing. The error is dropped:
    /// there is nothing to tell the user mid-workout, and it must not be logged.
    func estimate(now: Date = .now) async -> CycleEstimate {
        guard isOn, isAvailable,
            let data = try? await reader.data(since: now.addingTimeInterval(-Self.history)),
            isOn
        else { return .unknown }
        return CycleEstimator.estimate(data, now: now)
    }

    /// Call once, when a workout starts. What to ask about, or `.unknown` to stay quiet.
    func promptEstimate(for workoutID: UUID, now: Date = .now) async -> CycleEstimate {
        let estimate = await estimate(now: now)
        guard estimate != .unknown, prompts.shouldAsk(for: workoutID) else { return .unknown }
        return estimate
    }

    func answer(_ answer: CyclePromptPolicy.Answer, for workoutID: UUID) {
        prompts.answer(answer, for: workoutID)
    }
}
