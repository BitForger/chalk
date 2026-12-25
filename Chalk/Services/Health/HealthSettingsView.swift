import ChalkCore
import SwiftUI

/// Apple Health options. Settings pushes it onto its navigation stack.
struct HealthSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HealthSettingsContent(health: model.health, cycle: model.cycle)
    }
}

/// Separate from `HealthSettingsView` so previews and the debug screen can pass their own service.
struct HealthSettingsContent: View {
    let health: HealthService
    let cycle: CycleService
    @Environment(AppSettings.self) private var settings
    @Environment(\.openURL) private var openURL
    @State private var savesWorkouts = false
    @State private var isAsking = false
    @State private var usesCycleData = false
    @State private var isAskingForCycle = false
    @State private var error: (any Error)?

    var body: some View {
        Group {
            if health.isAvailable {
                form
            } else {
                ContentUnavailableView(
                    "Health Is Not Available", systemImage: "heart.slash",
                    description: Text("This device has no Apple Health data. Your workouts are still saved in Chalk."))
            }
        }
        .navigationTitle("Apple Health")
        .navigationBarTitleDisplayMode(.inline)
        .errorAlert($error)
    }

    private var form: some View {
        Form {
            Section {
                Toggle("Save Workouts", isOn: $savesWorkouts)
                    .disabled(isAsking)
            } footer: {
                Text("Changing or deleting a workout in Chalk also updates it in Health.")
            }
            permission
            if settings.savesToHealth && health.access == .authorized { pastWorkouts }
            problems
            cycleSection
            explanation
        }
        .task { await health.refresh() }
        .onAppear {
            savesWorkouts = settings.savesToHealth
            usesCycleData = cycle.isOn
        }
        .onChange(of: usesCycleData) { _, isOn in
            guard isOn != cycle.isOn else { return }
            if isOn { askForCycle() } else { cycle.turnOff() }
        }
        .onChange(of: savesWorkouts) { _, isOn in
            guard isOn != settings.savesToHealth else { return }
            if isOn { ask() } else { settings.savesToHealth = false }
        }
    }

    private func ask() {
        isAsking = true
        Task {
            do { try await health.turnOnSaving() } catch { self.error = error }
            savesWorkouts = settings.savesToHealth
            isAsking = false
        }
    }

    private func askForCycle() {
        isAskingForCycle = true
        Task {
            do { try await cycle.turnOn() } catch { self.error = error }
            usesCycleData = cycle.isOn
            isAskingForCycle = false
        }
    }

    private var cycleSection: some View {
        Section {
            Toggle("Use Cycle Data for Suggestions", isOn: $usesCycleData)
                .disabled(isAskingForCycle)
        } header: {
            Text("Cycle")
        } footer: {
            VStack(alignment: .leading) {
                // Health has menopause entries from iOS 27.
                if #available(iOS 27, *) {
                    Text("Chalk reads periods, contraception, pregnancy, lactation and menopause from Cycle Tracking in Health.")
                } else {
                    Text("Chalk reads periods, contraception, pregnancy and lactation from Cycle Tracking in Health.")
                }
                Text("When a period is logged or may be due soon, it may ask whether you’d like a lighter workout.")
                Text("The estimate can be wrong. It isn’t medical advice or birth control. Chalk doesn’t store or share this data.")
                Text("If nothing is suggested, check that Chalk may read Cycle Tracking in Settings.")
            }
        }
    }

    @ViewBuilder private var permission: some View {
        if health.access == .denied {
            Section {
                Label("Chalk Can’t Save to Health", systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                if health.waitingCount > 0 {
                    LabeledContent("Changes Waiting", value: health.waitingCount, format: .number)
                }
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            } footer: {
                VStack(alignment: .leading) {
                    // Where the switch is depends on the iOS version.
                    Text("In Settings, go to Apps, Chalk, Health and turn on Workouts. If Health is not listed there, go to Apps, Health, Data Access & Devices, Chalk.")
                    if settings.savesToHealth {
                        Text("Chalk then saves what is waiting.")
                    } else {
                        Text("Then come back and turn on Save Workouts.")
                    }
                }
            }
        } else if health.access == .notDetermined && settings.savesToHealth {
            Section {
                Button("Allow Access", action: ask)
                    .disabled(isAsking)
            } footer: {
                Text("Chalk needs your permission before it can save workouts to Health.")
            }
        }
    }

    private var pastWorkouts: some View {
        Section {
            if let backfill = health.backfill, backfill.isRunning {
                ProgressView(value: Double(backfill.saved + backfill.failed), total: Double(max(backfill.total, 1))) {
                    Text("Saving \(backfill.saved + backfill.failed) of \(backfill.total)")
                }
            } else if health.unsavedCount > 0 {
                Button("Save Past Workouts") { Task { await health.savePastWorkouts() } }
            } else {
                Label("All Workouts Are in Health", systemImage: "checkmark.circle")
            }
            if let backfill = health.backfill, !backfill.isRunning {
                LabeledContent("Saved", value: backfill.saved, format: .number)
                if backfill.failed > 0 {
                    LabeledContent("Not Saved", value: backfill.failed, format: .number)
                }
            }
        } header: {
            Text("Past Workouts")
        } footer: {
            if health.unsavedCount > 0, health.backfill?.isRunning != true {
                Text("Not in Health yet: \(health.unsavedCount). This includes imported workouts.")
            }
        }
    }

    @ViewBuilder private var problems: some View {
        if let problem = health.lastProblem {
            Section("Last Problem") {
                VStack(alignment: .leading) {
                    Text(problem.message)
                    Text(problem.date, format: .dateTime.day().month().year().hour().minute())
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                if health.waitingCount > 0, health.access == .authorized, settings.savesToHealth {
                    LabeledContent("Changes Waiting", value: health.waitingCount, format: .number)
                    Button("Try Again", action: health.retryNow)
                }
            }
        }
    }

    private var explanation: some View {
        Section("What Chalk Uses") {
            VStack(alignment: .leading) {
                Text("Saves").font(.headline)
                Text("Finished workouts as strength training, with their title, start and end. Chalk never estimates calories.")
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            VStack(alignment: .leading) {
                Text("Reads").font(.headline)
                Text("Your body weight, if you allow it, and cycle data if you turn that on. It stays on this device. Chalk never changes it.")
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

#Preview(traits: .sampleData) {
    NavigationStack { HealthSettingsView() }
}
