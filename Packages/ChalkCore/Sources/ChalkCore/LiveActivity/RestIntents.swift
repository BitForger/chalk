import Foundation

/// Carries Live Activity buttons to the app's rest timer.
///
/// The system runs a `LiveActivityIntent` inside the app, launching it in the background if needed. The timer
/// therefore has a single owner, and the widget extension never writes shared data.
@MainActor
public enum RestCommands {
    public enum Command: Equatable, Sendable {
        case add(TimeInterval)
        case skip
    }

    private static var handler: ((Command) async -> Void)?

    public static func connect(_ handler: @escaping (Command) async -> Void) { self.handler = handler }

    /// Waits a moment for the app to finish launching. Does nothing if it could not open its store.
    public static func send(_ command: Command) async {
        for _ in 0..<50 where handler == nil { try? await Task.sleep(for: .milliseconds(100)) }
        await handler?(command)
    }
}

#if os(iOS)
import AppIntents

public struct AddRestTimeIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Add Rest Time"
    public static let isDiscoverable = false
    public static let seconds: TimeInterval = 15

    public init() {}

    public func perform() async throws -> some IntentResult {
        await RestCommands.send(.add(Self.seconds))
        return .result()
    }
}

public struct SkipRestIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Skip Rest"
    public static let isDiscoverable = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        await RestCommands.send(.skip)
        return .result()
    }
}
#endif
