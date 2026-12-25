#if DEBUG
import ChalkCore
import Foundation

/// Made-up Cycle Tracking data for UI tests and trying the question in the simulator:
/// `-cycle-sample period` or `-cycle-sample soon`.
nonisolated struct CycleSampleReader: CycleReading {
    private let isOnPeriod: Bool

    init?(arguments: [String]) {
        guard let index = arguments.firstIndex(of: "-cycle-sample"), arguments.indices.contains(index + 1),
              ["period", "soon"].contains(arguments[index + 1]) else { return nil }
        isOnPeriod = arguments[index + 1] == "period"
    }

    var isAvailable: Bool { true }
    func requestAccess() async throws {}

    func data(since date: Date) async throws -> CycleData {
        let day: TimeInterval = 24 * 60 * 60
        // Four weeks apart. The newest is today, or else the next one is due today.
        let starts = (isOnPeriod ? [0, 28, 56, 84] : [28, 56, 84, 112]).map { Date.now - Double($0) * day }
        var data = CycleData()
        data.flow = starts.map { CycleData.Flow(start: $0, end: $0 + 60, isCycleStart: true) }
        return data
    }
}
#endif
