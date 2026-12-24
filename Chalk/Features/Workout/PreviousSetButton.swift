import SwiftUI

/// The same set last time. Tapping copies it.
struct PreviousSetButton: View {
    let summary: String?
    let onCopy: () -> Void

    var body: some View {
        Button(action: onCopy) {
            Text(summary ?? "–")
                .font(.subheadline)
                .monospacedDigit()
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .tint(.secondary)
        .disabled(summary == nil)
        .accessibilityLabel(summary.map { Text("Previous: \($0)") } ?? Text("No previous set"))
        .accessibilityHint(summary == nil ? "" : String(localized: "Copies these numbers"))
    }
}
