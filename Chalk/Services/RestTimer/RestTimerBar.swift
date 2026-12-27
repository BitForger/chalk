import SwiftUI

/// The running rest timer with its controls, for when the rest screen is closed. Empty when no timer runs.
struct RestTimerBar: View {
    /// Opens the rest screen.
    var onOpen: (() -> Void)?

    @Environment(RestTimer.self) private var timer

    var body: some View {
        if let interval = timer.interval {
            VStack(spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        countdown(interval)
                        Spacer(minLength: 0)
                        controls
                    }
                    VStack(spacing: 8) {
                        countdown(interval)
                        HStack(spacing: 8) { controls }
                    }
                }
                TimelineView(.periodic(from: interval.lowerBound, by: 0.5)) { timeline in
                    Capsule()
                        .fill(.white.opacity(0.18))
                        .overlay {
                            GeometryReader { geometry in
                                Capsule()
                                    .fill(Brand.lilac)
                                    .frame(width: geometry.size.width * interval.fractionLeft(at: timeline.date))
                            }
                        }
                }
                .frame(height: 5)
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .foregroundStyle(.white)
            .background(Brand.night, in: .rect(cornerRadius: 24))
            // Night is almost black on a dark screen.
            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(Brand.lilac.opacity(0.25)) }
            .environment(\.colorScheme, .dark)
            .transition(.opacity)
        }
    }

    @ViewBuilder private func countdown(_ interval: ClosedRange<Date>) -> some View {
        if let onOpen {
            Button(action: onOpen) { RestCountdown(interval: interval).contentShape(.rect) }
                .buttonStyle(.plain)
                .accessibilityHint("Shows the rest screen")
        } else {
            RestCountdown(interval: interval)
        }
    }

    @ViewBuilder private var controls: some View {
        Group {
            RestTimeButton(seconds: -15)
            RestTimeButton(seconds: 15)
            Button { timer.stop() } label: {
                Text("Skip")
                    .font(.headline)
                    .foregroundStyle(Brand.cobalt)
                    .frame(minWidth: 60, minHeight: 44)
                    .background(.white, in: .capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Skip rest")
        }
        .lineLimit(1)
        .fixedSize()
        // Keeps the buttons in one row, so the bar never covers the sets behind it.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Adds or takes away some rest. For dark backgrounds.
struct RestTimeButton: View {
    let seconds: Int
    var height: CGFloat = 44

    @Environment(RestTimer.self) private var timer

    var body: some View {
        Button { timer.adjust(by: Double(seconds)) } label: {
            Text(verbatim: seconds < 0 ? "−\(-seconds)" : "+\(seconds)")
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(.white)
                .frame(minWidth: height * 1.15, minHeight: height)
                .background(.white.opacity(0.18), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(seconds < 0 ? Text("Remove \(-seconds) seconds") : Text("Add \(seconds) seconds"))
    }
}

private struct RestCountdown: View {
    let interval: ClosedRange<Date>

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Rest")
                .font(.caption)
                .foregroundStyle(Brand.paleLilac)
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
    RestTimerBar {}
        .padding()
        .onAppear { timer.start(seconds: 90) }
}
#endif
