import Foundation

/// What was logged, as plain values. It is read, judged and thrown away: deliberately not `Codable`,
/// so it cannot end up in a file, a backup or a message by accident.
public struct CycleData: Sendable, Equatable {
    public struct Flow: Sendable, Equatable {
        public enum Level: Sendable, CaseIterable {
            case unspecified, light, medium, heavy
            /// Logged as no bleeding. It is not a period day.
            case noFlow
        }

        public var start: Date
        public var end: Date
        /// `nil` when the app that logged it did not say.
        public var isCycleStart: Bool?
        public var level: Level

        public init(start: Date, end: Date, isCycleStart: Bool?, level: Level = .unspecified) {
            self.start = start
            self.end = end
            self.isCycleStart = isCycleStart
            self.level = level
        }
    }

    public struct Span: Sendable, Equatable {
        public var start: Date
        /// Far in the future while something is still going on.
        public var end: Date

        public init(start: Date, end: Date) {
            self.start = start
            self.end = end
        }
    }

    public struct Contraceptive: Sendable, Equatable {
        public enum Kind: Sendable, CaseIterable {
            case unspecified, implant, injection, intrauterineDevice, ring, oral, patch
        }

        public var kind: Kind
        public var span: Span

        public init(kind: Kind, span: Span) {
            self.kind = kind
            self.span = span
        }
    }

    public struct Menopause: Sendable, Equatable {
        public enum State: Sendable { case menopause, perimenopause, neither }

        public var state: State
        public var date: Date

        public init(state: State, date: Date) {
            self.state = state
            self.date = date
        }
    }

    public var flow: [Flow]
    public var contraceptives: [Contraceptive]
    /// Includes bleeding logged as during or after a pregnancy.
    public var pregnancies: [Span]
    public var lactation: [Span]
    public var menopause: [Menopause]

    public init(
        flow: [Flow] = [], contraceptives: [Contraceptive] = [], pregnancies: [Span] = [],
        lactation: [Span] = [], menopause: [Menopause] = []
    ) {
        self.flow = flow
        self.contraceptives = contraceptives
        self.pregnancies = pregnancies
        self.lactation = lactation
        self.menopause = menopause
    }
}
