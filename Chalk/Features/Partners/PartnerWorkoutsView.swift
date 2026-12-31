import ChalkCore
import SwiftUI

/// The workouts of one training partner, newest first.
struct PartnerWorkoutsView: View {
    let id: Partner.ID
    @Binding var selection: PartnerWorkout.ID?
    /// Whether the chosen workout appears in a second column rather than over the list.
    let showsWorkoutBeside: Bool

    @Environment(AppModel.self) private var app
    @Environment(\.confirm) private var confirm
    @Environment(\.dismiss) private var dismiss
    /// `nil` until they have been grouped for the first time.
    @State private var weeks: [TimelineWeek<PartnerWorkout>]?
    @State private var isLeaving = false
    @State private var error: (any Error)?

    var body: some View {
        let partner = app.following.partners.first { $0.id == id }
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            if let partner {
                list(partner)
            } else if !isLeaving {
                ContentUnavailableView(
                    "No Longer Shared", systemImage: "person.2.slash",
                    description: Text("You can’t see these workouts anymore. Ask your training partner for a new invitation."))
            }
        }
        .navigationTitle(partner?.displayName ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if partner != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("More", systemImage: "ellipsis") {
                        Button("Stop Following", systemImage: "person.badge.minus", role: .destructive, action: requestLeave)
                    }
                    .disabled(isLeaving)
                }
            }
        }
        .navigationDestination(item: showsWorkoutBeside ? .constant(nil) : $selection) { PartnerWorkoutView(id: $0) }
        .task { await app.following.refresh() }
        .task(id: partner?.refreshedAt) {
            if let partner { weeks = await PartnerWorkout.weeks(of: partner) }
        }
        .errorAlert($error)
    }

    private func list(_ partner: FollowedPartner) -> some View {
        List(selection: $selection) {
            PartnerStatus(partner: partner, error: app.following.lastError)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                .selectionDisabled()
            ForEach(weeks ?? []) { week in
                Section {
                    ForEach(week.workouts) { workout in
                        TimelineLink(
                            workout: workout, isLast: workout.id == week.workouts.last?.id,
                            cover: WorkoutCovers().cover(routineID: nil, exerciseIDs: workout.coverExerciseIDs))
                    }
                } header: {
                    WeekHeader(week: week)
                }
                .listSectionSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .navigationLinkIndicatorVisibility(.hidden)
        .refreshable { await app.following.refresh(force: true) }
        .overlay {
            if partner.workouts.isEmpty, !partner.needsNewerChalk {
                ContentUnavailableView(
                    "No Workouts Yet", systemImage: "calendar",
                    description: Text("Workouts your partner finishes appear here."))
            }
        }
    }

    private func requestLeave() {
        confirm(
            Text("Stop Following?"),
            message: Text("These workouts are removed from Chalk. To see them again, you need a new invitation."),
            button: "Stop Following", action: leave)
    }

    private func leave() {
        isLeaving = true
        Task {
            do {
                try await app.following.leave(id)
                dismiss()
            } catch {
                self.error = error
                isLeaving = false
            }
        }
    }
}

/// How recent the list is, and what may be missing from it.
private struct PartnerStatus: View {
    let partner: FollowedPartner
    let error: SharingError?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let refreshedAt = partner.refreshedAt {
                TimelineView(.everyMinute) { _ in
                    // The timeline's own date is the start of the minute, which can be before the refresh.
                    if refreshedAt.timeIntervalSinceNow > -60 {
                        Text("Updated just now")
                    } else {
                        Text("Updated \(refreshedAt.formatted(.relative(presentation: .named)))")
                    }
                }
            }
            if let error { Label(error.localizedDescription, systemImage: "exclamationmark.triangle") }
            if partner.needsNewerChalk {
                Label(
                    "Some workouts were saved with a newer version of Chalk. Update Chalk to see them.",
                    systemImage: "arrow.down.app")
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }
}

extension FollowedPartner {
    var displayName: String { name ?? String(localized: "Training Partner") }
}
