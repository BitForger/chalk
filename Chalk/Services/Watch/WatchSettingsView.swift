import ChalkCore
import SwiftUI

/// Apple Watch options. Settings pushes it onto its navigation stack.
struct WatchSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        WatchSettingsForm(watch: model.watch)
    }
}

struct WatchSettingsForm: View {
    @Bindable var watch: WatchService
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Group {
            if WatchService.isSupported {
                Form {
                    Section {
                        Toggle("Use Apple Watch", isOn: $settings.usesWatch)
                    } footer: {
                        Text("Your watch shows the workout from your iPhone, lets you complete sets and measures your heart rate. Its app opens when you start a workout.")
                    }
                    if settings.usesWatch { status }
                }
            } else {
                ContentUnavailableView(
                    "Apple Watch Not Supported", systemImage: "applewatch.slash",
                    description: Text("Apple Watch works with Chalk on iPhone."))
            }
        }
        .navigationTitle("Apple Watch")
        .errorAlert($watch.problem)
    }

    @ViewBuilder private var status: some View {
        Section {
            if !watch.isConnected {
                Label("Looking for Your Watch", systemImage: "applewatch")
            } else if !watch.isPaired {
                Label("No Apple Watch Paired", systemImage: "applewatch.slash")
            } else if !watch.isWatchAppInstalled {
                Label("Chalk Is Not on Your Watch", systemImage: "applewatch.radiowaves.left.and.right")
            } else {
                Label("Ready", systemImage: "checkmark.applewatch")
            }
        } footer: {
            if !watch.isConnected {
                Text("This takes a moment.")
            } else if !watch.isPaired {
                Text("Pair a watch in the Watch app on your iPhone.")
            } else if !watch.isWatchAppInstalled {
                Text("Open the Watch app on your iPhone, scroll to Chalk and tap Install.")
            } else if settings.savesToHealth {
                Text("Workouts recorded with your watch are saved to Apple Health with heart rate and energy.")
            } else {
                Text("Workouts are not saved to Apple Health. You can change that in the Apple Health settings.")
            }
        }
    }
}

#Preview(traits: .sampleData) {
    NavigationStack { WatchSettingsView() }
}
