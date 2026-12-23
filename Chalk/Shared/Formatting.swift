import Foundation

extension TimeInterval {
    /// `1h 5m`, for workout lengths.
    var workoutLength: String {
        Duration.seconds(self).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    /// `1:30`, for timers and timed sets.
    var clock: String {
        Duration.seconds(self).formatted(.time(pattern: self >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}
