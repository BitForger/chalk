import Foundation

// The raw values can come from a newer Chalk, so each has a fallback.

extension SharedWorkout.Exercise {
    /// Taken from the numbers in the sets if this Chalk does not know the style.
    public var tracking: TrackingStyle { TrackingStyle(rawValue: trackingRaw) ?? TrackingStyle(likelyFor: sets) }

    /// Without those this Chalk does not know.
    public var primaryMuscles: [Muscle] { primaryMusclesRaw.compactMap(Muscle.init) }
}

extension SharedWorkout.Set {
    public var kind: SetKind { SetKind(rawValue: kindRaw) ?? .working }
}

extension TrackingStyle {
    /// For an exercise that has been deleted or that only a newer Chalk knows.
    init(likelyFor sets: [SharedWorkout.Set]) {
        if sets.contains(where: { $0.distanceMeters != nil }) {
            self = .distanceAndDuration
        } else if sets.contains(where: { $0.durationSeconds != nil }) {
            self = .duration
        } else if sets.contains(where: { $0.weightKilograms != nil }) {
            self = .weightAndReps
        } else {
            self = sets.contains { $0.reps != nil } ? .bodyweightReps : .weightAndReps
        }
    }
}

// MARK: - JSON

extension SharedWorkout {
    /// The same workout always gives the same bytes. Dates are seconds since 2001-01-01 00:00 UTC.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .deferredToDate
        // JSON has no word for these. Without this, one bad number would stop all sharing.
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        return try encoder.encode(self)
    }

    /// Ignores what a newer Chalk added. Throws a `DecodingError` if something needed is missing.
    public init(data: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .deferredToDate
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        self = try decoder.decode(Self.self, from: data)
    }
}
