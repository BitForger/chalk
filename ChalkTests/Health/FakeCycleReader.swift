import ChalkCore
import Foundation
@testable import Chalk

/// Cycle Tracking in memory.
@MainActor final class FakeCycleReader: CycleReading {
    struct Failure: Error {}

    nonisolated let isAvailable: Bool
    var data = CycleData()
    var readError: (any Error)?
    var requestError: (any Error)?
    var duringRead: (() -> Void)?
    private(set) var requests = 0
    private(set) var reads: [Date] = []

    init(isAvailable: Bool = true) { self.isAvailable = isAvailable }

    @MainActor func requestAccess() async throws {
        requests += 1
        if let requestError { throw requestError }
    }

    @MainActor func data(since date: Date) async throws -> CycleData {
        reads.append(date)
        duringRead?()
        if let readError { throw readError }
        return data
    }
}
