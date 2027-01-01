import Combine
import Foundation
import Observation
import SwiftData

/// Holds statistics for a view and knows when they are out of date.
///
/// Use `revision` as the ID of the task that calls `load`. Changes made while the view is off screen are
/// remembered, and picked up when it appears again.
@Observable
final class StatisticsLoader<Value: Sendable> {
    private(set) var value: Value?
    private(set) var revision = 0
    /// For an alert. Dismissing it clears this, but not `hasFailed`.
    var error: (any Error)?
    private(set) var hasFailed = false

    @ObservationIgnored private var loadedRevision: Int?
    @ObservationIgnored private var subscriptions: Set<AnyCancellable> = []

    func load(_ read: () async throws -> Value) async {
        observeChanges()
        let revision = revision
        guard loadedRevision != revision else { return }
        do {
            // Several saves often arrive together. A newer one cancels this task, so only the last is read.
            if value != nil { try await Task.sleep(for: .milliseconds(150)) }
            let new = try await read()
            try Task.checkCancellation()
            value = new
            loadedRevision = revision
            hasFailed = false
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error
            hasFailed = true
        }
    }

    func retry() {
        hasFailed = false
        revision += 1
    }

    private func observeChanges() {
        guard subscriptions.isEmpty else { return }
        // Any save can matter, including imports. The rest change what "today" and "this week" mean.
        let names = [
            ModelContext.didSave, SyncService.didTakeIn, .NSCalendarDayChanged, .NSSystemTimeZoneDidChange,
            NSLocale.currentLocaleDidChangeNotification,
        ]
        for name in names {
            NotificationCenter.default.publisher(for: name)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.revision += 1 }
                .store(in: &subscriptions)
        }
    }
}
