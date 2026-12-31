import ChalkCore
import SwiftUI

/// Whether and with whom the user shares their workouts.
struct ShareWorkoutsSections: View {
    let sharing: SharingService
    let onInvite: () -> Void
    /// Shares from this device as well as from another one.
    let onShareHere: () -> Void
    let onStop: () -> Void

    @Environment(\.confirm) private var confirm

    var body: some View {
        switch sharing.state {
        case .unknown:
            Section("Share My Workouts") {
                problem
                if sharing.lastError == nil { ProgressView("Checking iCloud…") }
            }
        case .off:
            Section {
                problem
                WhatIsShared()
                Button("Invite a Training Partner", systemImage: "person.badge.plus", action: onInvite)
            } header: {
                Text("Share My Workouts")
            } footer: {
                Text("Sharing is off. Inviting someone copies your workouts to your iCloud.")
            }
        case .onOtherDevice(let share):
            Section {
                Text("You share your workouts from another device.")
                problem
                ParticipantRows(participants: share.participants)
                DisclosureGroup("What Is Shared") { WhatIsShared() }
                Button("Share from This Device Too", systemImage: "square.and.arrow.up", action: onShareHere)
            } header: {
                Text("Share My Workouts")
            } footer: {
                Text("Workouts you finish on this device are not shared until you turn it on here too.")
            }
            stopSection
        case .on(let share):
            Section {
                if let share {
                    ParticipantRows(participants: share.participants)
                } else if sharing.lastError == nil {
                    ProgressView("Checking iCloud…")
                }
                DisclosureGroup("What Is Shared") { WhatIsShared() }
                Button("Invite or Remove People", systemImage: "person.badge.plus", action: onInvite)
                    .disabled(share == nil)
            } header: {
                Text("Share My Workouts")
            }
            Section {
                LabeledContent("Last Upload") {
                    if sharing.isWorking {
                        ProgressView()
                    } else if let date = sharing.lastUpload {
                        Text(date, format: .dateTime.day().month().hour().minute())
                    } else {
                        Text("None yet")
                    }
                }
                problem
            } footer: {
                Text("Chalk uploads a workout when you finish or change it, and removes the copy when you delete it.")
            }
            stopSection
        }
    }

    @ViewBuilder private var problem: some View {
        // Nothing to try again here. Inviting someone turns sharing on again.
        if let ending = sharing.ending { warning(ending.error) }
        if let error = sharing.lastError {
            warning(error)
            Button("Try Again") { Task { await sharing.refresh() } }.disabled(sharing.isWorking)
        }
    }

    private func warning(_ error: SharingError) -> some View {
        Label(error.localizedDescription, systemImage: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor)
    }

    private var stopSection: some View {
        Section {
            Button("Stop Sharing", role: .destructive) {
                confirm(
                    Text("Stop Sharing Your Workouts?"),
                    message: Text("This deletes all copies from your iCloud, and your partners can no longer see them. Your own history doesn’t change."),
                    button: "Stop Sharing", action: onStop)
            }
        }
    }
}

private struct ParticipantRows: View {
    let participants: [OwnShare.Participant]

    var body: some View {
        if participants.isEmpty { Text("You haven’t invited anyone yet.").foregroundStyle(.secondary) }
        ForEach(participants) { participant in
            LabeledContent {
                if participant.hasAccepted { Text("Following") } else { Text("Not accepted yet") }
            } label: {
                if let name = participant.name { Text(name) } else { Text("Someone you invited") }
            }
        }
    }
}

/// Says it before the first invitation, and whenever the user wants to look it up.
private struct WhatIsShared: View {
    var body: some View {
        fact("What Partners See", "All your finished workouts, including past ones: titles, dates, exercises, sets, weights, reps, times and distances. They can’t change anything.")
        fact("What Stays Private", "Your notes, your effort ratings (RPE) and everything from Apple Health.")
        fact("Where the Copies Are", "In your own iCloud. Only people you invite can see them.")
    }

    private func fact(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.headline)
            Text(text).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
