import SwiftUI

/// The switch for iCloud Sync, what it is doing, and what it means for the user's data. Settings pushes it.
struct SyncSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var sync = model.sync
        Form {
            if sync.needsUpdate {
                Section { SyncUpdateNotice() }
            }
            Section {
                Toggle("iCloud Sync", isOn: $sync.isTurnedOn)
                SyncStateRow(state: sync.state)
            } footer: {
                Text("Keeps Chalk the same on your iPhone and iPad through your own iCloud. Turn it on for each device.")
            }
            Section {
                Text("Workouts, routines, plans, custom exercises and exercise settings such as favorites, notes and rest times.")
            } header: {
                Text("What Syncs")
            } footer: {
                Text("You finish a workout on the device where you started it. Your other devices show it after that.")
            }
            Section("Stays on Each Device") {
                Text("App settings such as units, your plate settings and anything Chalk reads from Apple Health.")
            }
            Section("Signing Out of iCloud") {
                Text("If you sign out of iCloud, or turn off iCloud for Chalk in the Settings app, while iCloud Sync is on, your synced data is removed from this device. What is already in iCloud stays there.")
                Text("To keep it on this device, turn off iCloud Sync here first. Sign out once it says Off.")
            }
        }
        .navigationTitle("iCloud Sync")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Shown while another device syncs with a newer version of Chalk.
struct SyncUpdateNotice: View {
    static let text = Text("One of your other devices has a newer version of Chalk. Update Chalk on this device too. Until then, some of your data may not sync.")

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text("Update Chalk")
                Self.text
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: "arrow.down.app").accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct SyncStateRow: View {
    let state: SyncService.State
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                detail?
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            // Large text needs the room more than the symbol does.
            if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: systemImage).accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var title: LocalizedStringKey {
        switch state {
        case .off: "Off"
        case .switching(turningOn: true): "Turning On…"
        case .switching(turningOn: false): "Turning Off…"
        case .waitingForRelaunch(turningOn: true): "Not Syncing Yet"
        case .waitingForRelaunch(turningOn: false): "Still Syncing"
        case .syncing: "Syncing…"
        case .upToDate: "Up to Date"
        case .problem: "Not Syncing"
        }
    }

    private var detail: Text? {
        switch state {
        case .off, .switching, .syncing:
            nil
        case .waitingForRelaunch(turningOn: true):
            Text("Close Chalk completely, then open it again to start syncing. Going to the Home Screen is not enough.")
        case .waitingForRelaunch(turningOn: false):
            Text("Close Chalk completely, then open it again to stop syncing. Going to the Home Screen is not enough.")
        case .upToDate(let date):
            Text("Last synced \(date, format: .dateTime.day().month().hour().minute())")
        case .problem(let problem):
            Text(problem.localizedDescription)
        }
    }

    private var systemImage: String {
        switch state {
        case .off: "icloud.slash"
        case .waitingForRelaunch: "arrow.clockwise.icloud"
        case .switching, .syncing: "arrow.triangle.2.circlepath.icloud"
        case .upToDate: "checkmark.icloud"
        case .problem: "exclamationmark.icloud"
        }
    }
}

#Preview(traits: .sampleData) {
    NavigationStack { SyncSettingsView() }
}
