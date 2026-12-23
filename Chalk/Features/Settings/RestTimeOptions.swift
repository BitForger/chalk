import Foundation

enum RestTimeOptions {
    static let standard: [Double] = [30, 45, 60, 75, 90, 105, 120, 150, 180, 210, 240, 300, 360, 420, 480, 600]

    /// The standard choices plus the saved one, so the picker always has something selected.
    static func including(_ current: Double) -> [Double] {
        standard.contains(current) ? standard : (standard + [current]).sorted()
    }

    /// `1 minute, 30 seconds`, because VoiceOver reads `1:30` as a time of day.
    static func spoken(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .wide))
    }
}
