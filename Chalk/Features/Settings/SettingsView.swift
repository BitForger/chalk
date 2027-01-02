import ChalkCore
import SwiftUI
import WatchConnectivity

/// Opens from the gear on Home, as a sheet.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var settings
    @Environment(RestTimer.self) private var restTimer
    @Environment(ExerciseLibrary.self) private var library
    /// Keeps the row while its screen is open, even once the last exercise has been allowed.
    @State private var hadAvoided = false

    var body: some View {
        @Bindable var settings = settings
        @Bindable var router = router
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
                    Toggle(isOn: $settings.raisesTargets) {
                        SettingsLabel("Raise Targets Automatically", systemImage: "chart.line.uptrend.xyaxis", color: .green)
                    }
                    NavigationLink {
                        WeightStepsView()
                    } label: {
                        SettingsLabel("Weight Steps", systemImage: "plusminus", color: .blue)
                    }
                    if hadAvoided || !library.avoidedIDs.isEmpty {
                        NavigationLink {
                            AvoidedExercisesView()
                        } label: {
                            SettingsLabel("Avoided Exercises", systemImage: "hand.raised.fill", color: .orange)
                        }
                    }
                } footer: {
                    Text("Routines ask for one more rep each time, then more weight once every set reaches the top of its rep range. When this is off, you see last time’s numbers.")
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
                    SettingsPicker(
                        title: "Rest Sound", systemImage: "speaker.wave.2.fill", color: .red,
                        selection: $settings.restSound
                    ) {
                        ForEach(RestSound.allCases) { Text($0.title).tag($0) }
                    }
                    .onChange(of: settings.restSound) { restTimer.soundDidChange() }
                    Toggle(isOn: $settings.startsRestAutomatically) {
                        SettingsLabel("Start Rest Automatically", systemImage: "play.fill", color: .purple)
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
                    NavigationLink {
                        AppIconView()
                    } label: {
                        SettingsLabel("App Icon", systemImage: "app.fill", color: .accentColor)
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
                        TrainingPartnersView()
                    } label: {
                        SettingsLabel("Training Partners", systemImage: "person.2.fill", color: .green)
                    }
                    NavigationLink {
                        SyncSettingsView()
                    } label: {
                        SettingsLabel("iCloud Sync", systemImage: "arrow.triangle.2.circlepath.icloud.fill", color: .blue)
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
                    WebLink(url: "https://ko-fi.com/bitforger") {
                        SettingsLabel("Tip the Developer", systemImage: "cup.and.saucer.fill", color: .brown)
                    }
                    // Colored like the other rows, not like a link in a text.
                    .tint(.primary)
                    .accessibilityHint("Opens Ko-fi in the browser")
                } footer: {
                    Text("Chalk is free. Tips are optional, go through Ko-fi and don’t unlock anything.")
                }
            }
            // Also opens from Home and from the first launch, together with Settings.
            .navigationDestination(isPresented: $router.isImportOpen) { DataTransferView() }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .onAppear { hadAvoided = !library.avoidedIDs.isEmpty }
        }
        // The app shows this too, but only once Settings has closed.
        .tellsOfFormerPartners()
    }
}

#Preview(traits: .sampleData) {
    SettingsView()
}
