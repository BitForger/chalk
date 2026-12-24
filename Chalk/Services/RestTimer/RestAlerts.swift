import Foundation

/// Tells the user that rest is over.
protocol RestAlerts: AnyObject {
    /// Replaces any earlier alert.
    func schedule(at end: Date)
    func cancel()
    /// The time ran out while the app was running.
    func restDidEnd(at end: Date)
    func finishScheduling() async
    /// Lets the user hear the chosen sound.
    func playSound()
}
