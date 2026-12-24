import ChalkCore
import SwiftUI
import Testing
@testable import Chalk

@MainActor @Suite struct SettingsTests {
    let defaults = UserDefaults(suiteName: "chalk.tests.\(UUID())")!

    @Test func everySettingSurvivesRelaunch() {
        let settings = AppSettings(defaults: defaults)
        let unit: WeightUnit = settings.weightUnit == .kilograms ? .pounds : .kilograms
        settings.weightUnit = unit
        settings.defaultRestSeconds = 90
        settings.startsRestAutomatically = false
        settings.keepsScreenAwake = true
        settings.savesToHealth = true
        settings.usesWatch = true
        settings.pinnedExerciseIDs = ["b", "a"]
        settings.appearance = .dark
        settings.hasFinishedOnboarding = true

        let relaunched = AppSettings(defaults: defaults)
        #expect(relaunched.weightUnit == unit)
        #expect(relaunched.defaultRestSeconds == 90)
        #expect(!relaunched.startsRestAutomatically)
        #expect(relaunched.keepsScreenAwake)
        #expect(relaunched.savesToHealth)
        #expect(relaunched.usesWatch)
        #expect(relaunched.pinnedExerciseIDs == ["b", "a"])
        #expect(relaunched.appearance == .dark)
        #expect(relaunched.hasFinishedOnboarding)
    }

    @Test func restOptionsContainTheDefaultAndAnySavedValue() {
        #expect(RestTimeOptions.standard.contains(AppSettings(defaults: defaults).defaultRestSeconds))
        #expect(RestTimeOptions.including(90) == RestTimeOptions.standard)
        let options = RestTimeOptions.including(100)
        #expect(options.contains(100))
        #expect(options == options.sorted())
    }

    @Test func versionComesFromTheBundle() {
        let version = AppVersion(info: ["CFBundleShortVersionString": "2.1", "CFBundleVersion": "34"])
        #expect(version.version == "2.1")
        #expect(version.build == "34")
        #expect(AppVersion.current.version != "–")
    }

    @Test func appearanceAppliesToTheWholeWindow() async throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let controller = UIHostingController(rootView: WindowAppearance(appearance: .dark))
        window.rootViewController = controller
        window.isHidden = false
        window.layoutIfNeeded()
        #expect(window.overrideUserInterfaceStyle == .dark)

        controller.rootView = WindowAppearance(appearance: .system)
        // SwiftUI applies the new root view on a later turn of the run loop.
        for _ in 0..<100 where window.overrideUserInterfaceStyle != .unspecified {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(window.overrideUserInterfaceStyle == .unspecified)
    }
}
