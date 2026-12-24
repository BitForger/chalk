import SwiftUI

/// Time since the workout started. The system draws it, so nothing here updates every second.
struct WorkoutElapsedTime: View {
    let start: Date

    var body: some View {
        Text(timerInterval: start...Date.distantFuture, countsDown: false)
            .font(.headline)
            .monospacedDigit()
            .accessibilityLabel("Elapsed time")
            .accessibilityValue(Text(start, style: .relative))
    }
}
