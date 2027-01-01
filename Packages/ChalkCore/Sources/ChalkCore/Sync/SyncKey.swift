import Foundation

/// Which item a document or a record is about.
public struct SyncKey: Hashable, Sendable, Comparable {
    public enum Kind: String, Sendable, CaseIterable {
        case workout, routine, plan, customExercise, preference, avoidedExercise
    }

    public let kind: Kind
    /// A UUID in its one spelling, or an exercise ID.
    public let id: String

    private init(kind: Kind, id: String) {
        self.kind = kind
        self.id = id
    }

    public static func workout(_ id: UUID) -> SyncKey { SyncKey(kind: .workout, id: id.uuidString) }
    public static func routine(_ id: UUID) -> SyncKey { SyncKey(kind: .routine, id: id.uuidString) }
    public static func plan(_ id: UUID) -> SyncKey { SyncKey(kind: .plan, id: id.uuidString) }
    public static func customExercise(_ id: String) -> SyncKey { SyncKey(kind: .customExercise, id: id) }
    public static func preference(_ exerciseID: String) -> SyncKey { SyncKey(kind: .preference, id: exerciseID) }
    public static func avoidedExercise(_ id: String) -> SyncKey { SyncKey(kind: .avoidedExercise, id: id) }

    public static func < (lhs: SyncKey, rhs: SyncKey) -> Bool {
        (lhs.kind.rawValue, lhs.id) < (rhs.kind.rawValue, rhs.id)
    }

    /// Only these, so that the name is ASCII, which CloudKit asks of a record name.
    private static let plain = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-_")
    /// CloudKit's limit. An item with a longer name stays on its device.
    static let longestRecordName = 255

    public var recordName: String {
        "\(kind.rawValue).\(id.addingPercentEncoding(withAllowedCharacters: Self.plain) ?? "")"
    }

    /// `nil` for anything `recordName` does not write, such as a kind that only a newer Chalk knows.
    public init?(recordName: String) {
        let parts = recordName.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, let kind = Kind(rawValue: String(parts[0])),
              let id = String(parts[1]).removingPercentEncoding else { return nil }
        self.init(kind: kind, id: id)
        let isUUID = kind == .workout || kind == .routine || kind == .plan
        guard self.recordName == recordName, !isUUID || UUID(uuidString: id)?.uuidString == id else { return nil }
    }
}

// A key is stored as its record name, also as the key of a dictionary.
extension SyncKey: Codable, CodingKeyRepresentable {
    private struct Name: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public var codingKey: any CodingKey { Name(stringValue: recordName) }

    public init?(codingKey: some CodingKey) {
        self.init(recordName: codingKey.stringValue)
    }

    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        guard let key = SyncKey(recordName: try value.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "Not a record name")
        }
        self = key
    }

    public func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(recordName)
    }
}
