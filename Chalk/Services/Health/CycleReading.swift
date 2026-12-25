import ChalkCore
import HealthKit

/// Reads cycle data. There is no way to write it, on purpose.
nonisolated protocol CycleReading: Sendable {
    var isAvailable: Bool { get }
    /// Asks to read. iOS never says whether it was allowed: a refusal just looks like no data.
    func requestAccess() async throws
    /// Everything logged that reaches past `date`.
    func data(since date: Date) async throws -> CycleData
}

/// Cycle Tracking in Apple Health. Kept apart from `HealthKitStore`, so turning on workout saving
/// never asks for any of this.
nonisolated struct HealthKitCycleReader: CycleReading {
    private let store = HKHealthStore()

    var isAvailable: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-health-unavailable") { return false }
        #endif
        return HKHealthStore.isHealthDataAvailable()
    }

    static var types: Set<HKCategoryType> {
        var identifiers: [HKCategoryTypeIdentifier] = [
            .menstrualFlow, .contraceptive, .pregnancy, .lactation,
            .bleedingDuringPregnancy, .bleedingAfterPregnancy,
        ]
        if #available(iOS 27, *) { identifiers.append(.menopausalState) }
        return Set(identifiers.map { HKCategoryType($0) })
    }

    @concurrent func requestAccess() async throws {
        try await store.requestAuthorization(toShare: [], read: Self.types)
    }

    /// Any failed query fails the whole read, so a missing pregnancy entry is never mistaken for none.
    @concurrent func data(since date: Date) async throws -> CycleData {
        var data = CycleData()
        data.flow = try await samples(.menstrualFlow, since: date).map { sample in
            CycleData.Flow(
                start: sample.startDate, end: sample.endDate,
                isCycleStart: sample.metadata?[HKMetadataKeyMenstrualCycleStart] as? Bool,
                level: Self.level(sample.value))
        }
        data.contraceptives = try await samples(.contraceptive, since: date).map { sample in
            CycleData.Contraceptive(kind: Self.kind(sample.value), span: Self.span(sample))
        }
        for identifier in [HKCategoryTypeIdentifier.pregnancy, .bleedingDuringPregnancy, .bleedingAfterPregnancy] {
            data.pregnancies += try await samples(identifier, since: date).map(Self.span)
        }
        data.lactation = try await samples(.lactation, since: date).map(Self.span)
        if #available(iOS 27, *) {
            do {
                data.menopause = try await samples(.menopausalState, since: date).map { sample in
                    CycleData.Menopause(state: Self.state(sample.value), date: sample.startDate)
                }
            } catch HKError.errorAuthorizationNotDetermined {
                // Turned on before updating iOS, so this type was never asked for.
            }
        }
        return data
    }

    private func samples(_ identifier: HKCategoryTypeIdentifier, since date: Date) async throws -> [HKCategorySample] {
        let query = HKSampleQueryDescriptor(
            predicates: [
                .categorySample(
                    type: HKCategoryType(identifier), predicate: HKQuery.predicateForSamples(withStart: date, end: nil))
            ],
            sortDescriptors: [])
        return try await query.result(for: store)
    }

    private static func span(_ sample: HKCategorySample) -> CycleData.Span {
        CycleData.Span(start: sample.startDate, end: sample.endDate)
    }

    static func level(_ value: Int) -> CycleData.Flow.Level {
        switch HKCategoryValueVaginalBleeding(rawValue: value) {
        case .light: .light
        case .medium: .medium
        case .heavy: .heavy
        case .some(.none): .noFlow
        default: .unspecified
        }
    }

    static func kind(_ value: Int) -> CycleData.Contraceptive.Kind {
        switch HKCategoryValueContraceptive(rawValue: value) {
        case .implant: .implant
        case .injection: .injection
        case .intrauterineDevice: .intrauterineDevice
        case .intravaginalRing: .ring
        case .oral: .oral
        case .patch: .patch
        default: .unspecified
        }
    }

    @available(iOS 27, *)
    static func state(_ value: Int) -> CycleData.Menopause.State {
        switch HKCategoryValueMenopausalState(rawValue: value) {
        case .some(.none): .neither
        case .perimenopause: .perimenopause
        // A value this version does not know counts as menopause, which only keeps Chalk quiet.
        default: .menopause
        }
    }
}
