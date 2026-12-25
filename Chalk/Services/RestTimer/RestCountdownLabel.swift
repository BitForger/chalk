import SwiftUI

/// The rest time left, as small text for places without room for the rest card. Empty when no timer runs.
struct RestCountdownLabel: View {
    @Environment(RestTimer.self) private var timer

    var body: some View {
        if let interval = timer.interval {
            HStack(spacing: 4) {
                Image(systemName: "timer")
                Text(timerInterval: interval, countsDown: true).monospacedDigit()
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Rest")
            .accessibilityValue(Text(timerInterval: interval, countsDown: true))
        }
    }
}
