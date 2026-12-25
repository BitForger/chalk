import SwiftUI

/// Ends the workout, and stands out once every set is ticked. A view of its own, so that ticking a set
/// does not run the whole workout screen again.
struct FinishWorkoutButton: View {
    let editor: WorkoutEditor
    let action: () -> Void

    var body: some View {
        let isReady = editor.canFinish && editor.unfinishedSetCount == 0
        Button("Finish", action: action)
            .bold()
            .modifier(Prominence(isOn: isReady))
            .accessibilityHint(isReady ? String(localized: "Every set is done") : "")
    }
}

/// The two styles have different types, so a ternary cannot choose between them.
private struct Prominence: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn { content.buttonStyle(.borderedProminent) } else { content }
    }
}
