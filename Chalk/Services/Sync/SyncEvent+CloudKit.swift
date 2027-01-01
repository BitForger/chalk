import CloudKit
import CoreData

nonisolated extension SyncNotice {
    /// CloudKit's reports from the moment of this call on, until nobody reads them any more.
    /// Ask before the store opens, or the first one can be missed.
    static func fromCloudKit() -> AsyncStream<SyncNotice> {
        let (notices, continuation) = AsyncStream.makeStream(of: SyncNotice.self)
        // SwiftData posts the events of the Core Data stack it runs on.
        nonisolated(unsafe) let events = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: nil
        ) { notification in
            let key = NSPersistentCloudKitContainer.eventNotificationUserInfoKey
            if let event = notification.userInfo?[key] as? NSPersistentCloudKitContainer.Event {
                continuation.yield(.event(SyncEvent(event)))
            }
        }
        nonisolated(unsafe) let account = NotificationCenter.default.addObserver(
            forName: .CKAccountChanged, object: nil, queue: nil
        ) { _ in
            continuation.yield(.accountChanged)
        }
        continuation.onTermination = { _ in
            NotificationCenter.default.removeObserver(events)
            NotificationCenter.default.removeObserver(account)
        }
        return notices
    }
}

nonisolated extension SyncEvent {
    init(_ event: NSPersistentCloudKitContainer.Event) {
        id = event.identifier
        kind = switch event.type {
        case .import: .download
        case .export: .upload
        default: .setup
        }
        stage = if let end = event.endDate {
            event.succeeded ? .succeeded(end) : .failed(event.error.flatMap(SharingError.ofSync))
        } else {
            .started
        }
    }
}

nonisolated extension SharingError {
    /// What the user can act on in an error of the sync. `nil` for a step that was cancelled.
    static func ofSync(_ error: any Error) -> SharingError? {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain {
            // Core Data's own word for a device without an iCloud account.
            if error.code == 134400 { return .noAccount }
            if let cause = error.userInfo[NSUnderlyingErrorKey] as? NSError { return ofSync(cause) }
        }
        let mapped = mapped(error, zone: .own)
        if mapped is CancellationError { return nil }
        switch mapped as? SharingError {
        case .noAccount, .restricted, .offline, .busy, .storageFull: return mapped as? SharingError
        // The others are about sharing workouts, and say nothing true about sync.
        default: return .failed(code: error.code)
        }
    }
}
