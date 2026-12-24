import SwiftUI

/// The same set last time. Tapping copies it.
struct PreviousSetButton: View {
    let summary: String?
    /// False once the set is completed, so a stray tap cannot replace what was logged.
    let canCopy: Bool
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
        .disabled(summary == nil || !canCopy)
        .accessibilityLabel(summary.map { Text("Previous: \($0)") } ?? Text("No previous set"))
        .accessibilityHint(summary == nil || !canCopy ? "" : String(localized: "Copies these numbers"))
    }
}
