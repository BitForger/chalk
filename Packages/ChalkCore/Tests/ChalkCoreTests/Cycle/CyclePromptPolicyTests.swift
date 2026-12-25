import ChalkCore
import Foundation
import Testing

@MainActor @Suite struct CyclePromptPolicyTests {
    let suite = "chalk.tests.\(UUID())"
    var defaults: UserDefaults { UserDefaults(suiteName: suite)! }

    /// Starts workouts until one asks. Returns how many stayed quiet.
    func quietWorkouts(_ policy: CyclePromptPolicy, then answer: CyclePromptPolicy.Answer) -> Int {
        for quiet in 0...20 {
            let id = UUID()
            if policy.shouldAsk(for: id) {
                policy.answer(answer, for: id)
                return quiet
            }
        }
        Issue.record("Never asked again")
        return .max
    }

    @Test func asksOncePerWorkout() {
        let policy = CyclePromptPolicy(defaults: nil)
        let id = UUID()
        #expect(policy.shouldAsk(for: id))
        #expect(!policy.shouldAsk(for: id))
    }

    @Test func asksLessOftenUpToALimitAndStartsOverAfterLighter() {
        let policy = CyclePromptPolicy(defaults: defaults)
        let gaps = (0..<8).map { _ in quietWorkouts(policy, then: .asPlanned) }
        #expect(gaps == [0, 0, 0, 2, 4, 6, 8, 8])
        #expect(quietWorkouts(policy, then: .lighter) == 8)
        #expect((0..<4).map { _ in quietWorkouts(policy, then: .asPlanned) } == [0, 0, 0, 2])
    }

    @Test func countsAnAnswerOnce() {
        let policy = CyclePromptPolicy(defaults: nil)
        let id = UUID()
        #expect(policy.shouldAsk(for: id))
        for _ in 0..<3 { policy.answer(.asPlanned, for: id) }
        policy.answer(.asPlanned, for: UUID())
        #expect(quietWorkouts(policy, then: .asPlanned) == 0)
    }

    @Test func countersSurviveARelaunch() {
        let first = CyclePromptPolicy(defaults: defaults)
        for _ in 0..<3 { _ = quietWorkouts(first, then: .asPlanned) }
        #expect(quietWorkouts(CyclePromptPolicy(defaults: defaults), then: .asPlanned) == 2)
    }

    @Test func storesTwoSmallNumbersAndNothingElse() throws {
        let policy = CyclePromptPolicy(defaults: defaults)
        var written: Set<String> = []
        for round in 0..<60 {
            let id = UUID()
            if policy.shouldAsk(for: id) { policy.answer(round % 17 == 16 ? .lighter : .asPlanned, for: id) }
            let stored = defaults.persistentDomain(forName: suite) ?? [:]
            for (key, value) in stored {
                written.insert(key)
                let number = try #require(value as? Int)
                #expect((1...8).contains(number))
            }
        }
        #expect(written == ["cyclePrompt.asPlannedInARow", "cyclePrompt.skipsLeft"])
        policy.reset()
        #expect((defaults.persistentDomain(forName: suite) ?? [:]).isEmpty)
    }
}
