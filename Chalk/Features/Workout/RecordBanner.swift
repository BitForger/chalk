import SwiftUI

/// Drops in for a few seconds when a set breaks a record.
struct RecordBanner: View {
    @Binding var announcement: WorkoutEditor.RecordAnnouncement?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let announcement {
                Button { self.announcement = nil } label: {
                    Label {
                        VStack(alignment: .leading) {
                            Text("New Record").font(.headline)
                            Text("\(announcement.exerciseName): \(WorkoutRecordBook.names(of: announcement.kinds))")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "trophy.fill").font(.title2).foregroundStyle(.orange)
                    }
                    .multilineTextAlignment(.leading)
                    .padding()
                    .background(.regularMaterial, in: .rect(cornerRadius: 16))
                    .shadow(radius: 8, y: 2)
                }
                .buttonStyle(.plain)
                .padding(.horizontal)
                .accessibilityHint("Dismisses this message")
                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                .id(announcement.id)
            }
        }
        .animation(.default, value: announcement)
        .sensoryFeedback(.impact(weight: .heavy), trigger: announcement?.id) { _, new in new != nil }
        .task(id: announcement?.id) { await dismissLater() }
    }

    private func dismissLater() async {
        guard let current = announcement else { return }
        AccessibilityNotification.Announcement(
            String(localized: "New record: \(WorkoutRecordBook.names(of: current.kinds))")).post()
        try? await Task.sleep(for: .seconds(4))
        if !Task.isCancelled { announcement = nil }
    }
}
