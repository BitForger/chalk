import Foundation

/// The timing of a moving figure: rest at the start, move to the end, rest, move back.
public enum FigureMovement {
    static let rest = 0.5
    static let travel = 1.4

    /// How far the movement is, 0 to 1, after this many seconds.
    public static func progress(after seconds: TimeInterval) -> Double {
        let half = rest + travel
        let time = seconds.truncatingRemainder(dividingBy: 2 * half)
        let moved = min(max((time.truncatingRemainder(dividingBy: half) - rest) / travel, 0), 1)
        // Eases in and out.
        let eased = (1 - cos(moved * .pi)) / 2
        return time < half ? eased : 1 - eased
    }
}
