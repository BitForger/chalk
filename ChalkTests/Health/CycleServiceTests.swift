import ChalkCore
import Foundation
import HealthKit
import Testing
@testable import Chalk

@MainActor @Suite struct CycleServiceTests {
    let settingsSuite = "chalk.tests.\(UUID())"
    let countersSuite = "chalk.tests.\(UUID())"
    let settings: AppSettings
    let reader = FakeCycleReader()
    let service: CycleService
    let now = Date.now

    init() {
        settings = AppSettings(defaults: UserDefaults(suiteName: settingsSuite))
        service = CycleService(settings: settings, reader: reader, defaults: UserDefaults(suiteName: countersSuite))
        reader.data = CycleData(flow: [CycleData.Flow(start: now, end: now, isCycleStart: true)])
    }

    func stored(_ suite: String) -> [String: Any] {
        UserDefaults.standard.persistentDomain(forName: suite) ?? [:]
    }

    @Test func offByDefaultAndReadsNothing() async {
        #expect(!settings.usesCycleData && !service.isOn)
        #expect(await service.estimate(now: now) == .unknown)
        #expect(await service.promptEstimate(for: UUID(), now: now) == .unknown)
        #expect(reader.reads.isEmpty && reader.requests == 0)
    }

    @Test func readsAgainEveryTimeAndStoresNothingItRead() async throws {
        try await service.turnOn()
        #expect(await service.estimate(now: now) == .onPeriod)
        reader.data = CycleData()
        #expect(await service.estimate(now: now) == .unknown)
        #expect(reader.reads.count == 2 && reader.requests == 1)
        #expect(Set(stored(settingsSuite).keys) == ["usesCycleData"])
        #expect(stored(countersSuite).isEmpty)
        let days = now.timeIntervalSince(try #require(reader.reads.first)) / 86_400
        #expect((365...367).contains(days))
    }

    @Test func failureIsUnknown() async throws {
        try await service.turnOn()
        reader.readError = FakeCycleReader.Failure()
        #expect(await service.estimate(now: now) == .unknown)
    }

    @Test func staysOffWhenAskingFailsOrHealthIsUnavailable() async throws {
        reader.requestError = FakeCycleReader.Failure()
        await #expect(throws: FakeCycleReader.Failure.self) { try await service.turnOn() }
        #expect(!service.isOn)

        let missing = FakeCycleReader(isAvailable: false)
        let unavailable = CycleService(settings: settings, reader: missing, defaults: nil)
        try await unavailable.turnOn()
        #expect(!unavailable.isOn && missing.requests == 0)
        settings.usesCycleData = true
        #expect(await unavailable.estimate(now: now) == .unknown)
        #expect(missing.reads.isEmpty)
    }

    @Test func turningOffDropsEverything() async throws {
        try await service.turnOn()
        for _ in 0..<3 {
            let id = UUID()
            #expect(await service.promptEstimate(for: id, now: now) == .onPeriod)
            service.answer(.asPlanned, for: id)
        }
        #expect(!stored(countersSuite).isEmpty)
        service.turnOff()
        #expect(stored(countersSuite).isEmpty)
        #expect(await service.estimate(now: now) == .unknown)
    }

    @Test func turningOffDuringAReadGivesNoAnswer() async throws {
        try await service.turnOn()
        reader.duringRead = { service.turnOff() }
        #expect(await service.estimate(now: now) == .unknown)
    }

    @Test func healthValuesMapToPlainOnes() {
        #expect(HealthKitCycleReader.level(HKCategoryValueVaginalBleeding.none.rawValue) == .noFlow)
        #expect(HealthKitCycleReader.level(HKCategoryValueVaginalBleeding.heavy.rawValue) == .heavy)
        #expect(HealthKitCycleReader.kind(HKCategoryValueContraceptive.intravaginalRing.rawValue) == .ring)
        if #available(iOS 27, *) {
            #expect(HealthKitCycleReader.state(HKCategoryValueMenopausalState.none.rawValue) == .neither)
            #expect(HealthKitCycleReader.state(HKCategoryValueMenopausalState.perimenopause.rawValue) == .perimenopause)
        }
    }

    @Test func asksOnlyForCycleTypes() {
        let names = Set(HealthKitCycleReader.types.map(\.identifier))
        #expect(names.count == (ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 ? 7 : 6))
        #expect(names.contains(HKCategoryTypeIdentifier.menstrualFlow.rawValue))
    }
}
