import SwiftUI

/// The running rest timer with its controls. The live workout screen shows it. Empty when no timer runs.
struct RestTimerBar: View {
    @Environment(RestTimer.self) private var timer

    var body: some View {
        if let interval = timer.interval {
            VStack(spacing: 8) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        RestCountdown(interval: interval)
                        Spacer(minLength: 0)
                        controls
                    }
                    VStack(spacing: 8) {
                        RestCountdown(interval: interval)
                        HStack(spacing: 12) { controls }
                    }
                }
                ProgressView(timerInterval: interval, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .accessibilityHidden(true)
            }
            .padding(12)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
            .padding(.vertical, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    @ViewBuilder private var controls: some View {
        Group {
            Button("−15") { timer.adjust(by: -15) }
                .accessibilityLabel("Remove 15 seconds")
            Button("+15") { timer.adjust(by: 15) }
                .accessibilityLabel("Add 15 seconds")
            Button("Skip") { timer.stop() }
                .accessibilityLabel("Skip rest")
        }
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
        .buttonStyle(.bordered)
        .controlSize(.large)
        // Keeps the buttons in one row, so the bar never covers the sets behind it.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

private struct RestCountdown: View {
    let interval: ClosedRange<Date>

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Rest")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(timerInterval: interval, countsDown: true)
                .font(.title2.bold())
                .monospacedDigit()
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview(traits: .sampleData) {
    @Previewable @Environment(RestTimer.self) var timer
    RestTimerBar()
        .padding()
        .onAppear { timer.start(seconds: 90) }
}
#endif
