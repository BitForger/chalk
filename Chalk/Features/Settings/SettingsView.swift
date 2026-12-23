import ChalkCore
import SwiftUI
import WatchConnectivity

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section {
                    SettingsPicker(
                        title: "Weight Unit", systemImage: "scalemass.fill", color: .blue,
                        selection: $settings.weightUnit
                    ) {
                        ForEach(WeightUnit.allCases) { Text($0.title).tag($0) }
                    }
                } footer: {
                    Text("This only changes how weights are shown. The weights you have logged stay the same.")
                }

                Section {
                    SettingsPicker(
                        title: "Default Rest Time", systemImage: "timer", color: .orange,
                        selection: $settings.defaultRestSeconds
                    ) {
                        ForEach(RestTimeOptions.including(settings.defaultRestSeconds), id: \.self) { seconds in
                            Text(seconds.clock)
                                .accessibilityLabel(RestTimeOptions.spoken(seconds))
                                .tag(seconds)
                        }
                    }
                    Toggle(isOn: $settings.startsRestAutomatically) {
                        SettingsLabel("Start Rest Automatically", systemImage: "play.fill", color: .green)
                    }
                    Toggle(isOn: $settings.keepsScreenAwake) {
                        SettingsLabel("Keep Screen Awake", systemImage: "sun.max.fill", color: .indigo)
                    }
                } header: {
                    Text("During a Workout")
                } footer: {
                    Text("Automatic rest starts when you complete a set. Keeping the screen awake uses more battery.")
                }

                Section {
                    SettingsPicker(
                        title: "Appearance", systemImage: "circle.lefthalf.filled", color: .gray,
                        selection: $settings.appearance
                    ) {
                        ForEach(Appearance.allCases) { Text($0.title).tag($0) }
                    }
                }

                Section {
                    NavigationLink {
                        HealthSettingsView()
                    } label: {
                        SettingsLabel("Apple Health", systemImage: "heart.fill", color: .pink)
                    }
                    // False on iPad, which cannot be paired with a watch.
                    if WCSession.isSupported() {
                        NavigationLink {
                            WatchSettingsView()
                        } label: {
                            SettingsLabel("Apple Watch", systemImage: "applewatch", color: Color(white: 0.35))
                        }
                    }
                    NavigationLink {
                        DataTransferView()
                    } label: {
                        SettingsLabel("Import & Backup", systemImage: "arrow.up.arrow.down", color: .teal)
                    }
                }

                Section {
                    NavigationLink {
                        AboutView()
                    } label: {
                        SettingsLabel("About Chalk", systemImage: "info", color: .accentColor)
                    }
                }
            }
            .navigationTitle("Settings")
        }
    }
}

#Preview(traits: .sampleData) {
    SettingsView()
}
