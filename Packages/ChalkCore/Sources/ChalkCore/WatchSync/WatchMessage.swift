import Foundation

/// Everything the phone and the watch say to each other.
///
/// The phone owns the data and always sends its whole current `WatchState`.
/// The watch always sends every command the phone has not confirmed yet, oldest first.
/// Because each message contains everything still relevant, any of them may be lost, repeated or late.
public enum WatchMessage: Codable, Equatable, Sendable {
    case state(WatchState)
    case commands([WatchCommand])

    /// Raise this when an older app could no longer read the messages correctly.
    public static let version = 1

    private struct Envelope: Codable {
        var version: Int
        var message: WatchMessage
    }

    private struct VersionOnly: Decodable { var version: Int }

    public func encoded() throws -> Data {
        try JSONEncoder().encode(Envelope(version: Self.version, message: self))
    }

    /// `nil` for a version this app does not know, or for data it cannot read.
    public init?(data: Data) {
        let decoder = JSONDecoder()
        guard
            let version = try? decoder.decode(VersionOnly.self, from: data).version, version == Self.version,
            let envelope = try? decoder.decode(Envelope.self, from: data)
        else { return nil }
        self = envelope.message
    }
}
