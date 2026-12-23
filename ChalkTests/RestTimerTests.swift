import Foundation
import Testing
@testable import Chalk

@MainActor @Suite struct RestTimerTests {
    let defaults = UserDefaults(suiteName: "chalk.tests.\(UUID())")!

    @Test func survivesRelaunch() {
        RestTimer(defaults: defaults).start(seconds: 90)
        let relaunched = RestTimer(defaults: defaults)
        #expect(relaunched.isRunning())
        #expect(relaunched.duration == 90)
    }

    @Test func removingMoreThanIsLeftStopsIt() {
        let timer = RestTimer(defaults: defaults)
        timer.start(seconds: 20)
        timer.adjust(by: 30)
        #expect(timer.duration == 50)
        timer.adjust(by: -60)
        #expect(!timer.isRunning())
        #expect(timer.endDate == nil)
    }
}
