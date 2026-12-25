import ChalkCore
import SwiftUI

/// The muscle card as a list row. Opens `MuscleSheet`, which the screen presents: a row can disappear.
struct MuscleSummaryCard: View {
    let summary: MuscleLoadSummary
    /// Has VoiceOver say how many of each muscle's sets are done.
    let showsProgress: Bool
    var lastLine: Text?
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                MuscleSummaryRow(summary: summary, showsProgress: showsProgress, lastLine: lastLine)
                // Large text needs the room.
                if !typeSize.isAccessibilitySize {
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// The large muscle map in a sheet of its own.
struct MuscleSheet: View {
    let summary: MuscleLoadSummary
    /// Also shows how many of the sets are done.
    let showsProgress: Bool

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                MuscleLoadDetail(summary: summary, showsProgress: showsProgress)
                    .padding()
            }
            .navigationTitle("Muscles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        // The body's pale gray is lost on the see-through sheet of iOS 26 and later.
        .presentationBackground(Color(.systemBackground))
    }
}

#if DEBUG
#Preview("Card") {
    List {
        MuscleSummaryCard(summary: .preview(done: 4), showsProgress: true, lastLine: Text("4 of 25 sets")) {}
    }
}

#Preview("Sheet") {
    MuscleSheet(summary: .preview(done: 4), showsProgress: true)
}
#endif
